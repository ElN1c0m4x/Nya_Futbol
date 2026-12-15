-- NYA Fútbol · esquema de la base en Supabase
-- Pegar completo en Supabase → SQL Editor → Run. Se puede correr más de una vez.

-- 1) Administradores: solo los usuarios cargados acá pueden editar productos y fotos.
create table if not exists public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);
alter table public.admins enable row level security; -- sin políticas: nadie lo lee desde la web

create or replace function public.es_admin()
returns boolean
language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.admins where user_id = auth.uid()) $$;

-- 2) Productos
create table if not exists public.productos (
  id uuid primary key default gen_random_uuid(),
  nombre text not null check (char_length(nombre) between 2 and 120),
  detalle text not null default '',
  marca text,
  categoria text not null default 'otros' check (categoria in ('arg', 'sel', 'eur', 'sud', 'nino', 'otros')),
  retro boolean not null default false,
  linea text not null default 'adulto' check (linea in ('adulto', 'nino')),
  etiqueta text,                                   -- ej: "Nuevo", "Más pedido"
  precio integer check (precio is null or precio >= 0), -- en pesos; vacío = "a confirmar"
  talles jsonb not null default '{}'::jsonb,       -- stock por talle, ej: {"S":2,"M":0,"L":5}
  talles_info text,                                -- texto libre, ej: "Hasta XL (amplio)"
  foto_url text,
  instagram_post text,                             -- código de la publicación (opcional)
  likes integer not null default 0,
  orden integer not null default 0,                -- menor = aparece primero
  activo boolean not null default true,            -- false = oculto en la web
  creado timestamptz not null default now()
);
alter table public.productos enable row level security;

drop policy if exists "web ve productos activos" on public.productos;
create policy "web ve productos activos" on public.productos
  for select using (activo or public.es_admin());

drop policy if exists "admin crea" on public.productos;
create policy "admin crea" on public.productos
  for insert to authenticated with check (public.es_admin());

drop policy if exists "admin edita" on public.productos;
create policy "admin edita" on public.productos
  for update to authenticated using (public.es_admin()) with check (public.es_admin());

drop policy if exists "admin borra" on public.productos;
create policy "admin borra" on public.productos
  for delete to authenticated using (public.es_admin());

-- 3) Fotos (bucket público para ver; solo admins suben, cambian o borran)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', true, 5242880, array['image/webp', 'image/jpeg', 'image/png'])
on conflict (id) do nothing;

drop policy if exists "admin sube fotos" on storage.objects;
create policy "admin sube fotos" on storage.objects
  for insert to authenticated with check (bucket_id = 'fotos' and public.es_admin());

drop policy if exists "admin cambia fotos" on storage.objects;
create policy "admin cambia fotos" on storage.objects
  for update to authenticated using (bucket_id = 'fotos' and public.es_admin());

drop policy if exists "admin borra fotos" on storage.objects;
create policy "admin borra fotos" on storage.objects
  for delete to authenticated using (bucket_id = 'fotos' and public.es_admin());

-- 4) Varias fotos por producto (la primera es la principal; foto_url = fotos[0])
alter table public.productos add column if not exists fotos jsonb not null default '[]'::jsonb;
update public.productos set fotos = jsonb_build_array(foto_url) where fotos = '[]'::jsonb and foto_url is not null;

-- 5) Categorías libres (además de las fijas se pueden crear nuevas desde el panel)
alter table public.productos drop constraint if exists productos_categoria_check;
alter table public.productos drop constraint if exists productos_categoria_largo;
alter table public.productos add constraint productos_categoria_largo check (char_length(categoria) between 1 and 40);

-- 6) Ajustes de la tienda (datos para transferencia). La web los lee; solo admins los cambian.
create table if not exists public.ajustes (
  clave text primary key,
  valor text not null default ''
);
alter table public.ajustes enable row level security;
grant select on public.ajustes to anon, authenticated;
grant insert, update, delete on public.ajustes to authenticated;

drop policy if exists "web ve ajustes" on public.ajustes;
create policy "web ve ajustes" on public.ajustes for select using (true);

drop policy if exists "admin crea ajustes" on public.ajustes;
create policy "admin crea ajustes" on public.ajustes
  for insert to authenticated with check (public.es_admin());

drop policy if exists "admin edita ajustes" on public.ajustes;
create policy "admin edita ajustes" on public.ajustes
  for update to authenticated using (public.es_admin()) with check (public.es_admin());

insert into public.ajustes (clave) values ('pago_alias'), ('pago_cbu'), ('pago_titular'), ('pago_banco')
on conflict (clave) do nothing;

-- 7) Inicio: carrusel de camisetas grandes (se edita desde el panel, pestaña Inicio)
create table if not exists public.inicio (
  id uuid primary key default gen_random_uuid(),
  orden integer not null default 0,
  activo boolean not null default true,
  big text not null check (char_length(big) between 1 and 20),   -- palabra grande de fondo
  etiqueta text not null default '',                             -- texto vertical
  nombre text not null check (char_length(nombre) between 2 and 120),
  detalle text not null default '',
  marca text not null default '',
  tipo text not null default 'Camiseta titular',
  color1 text not null default '#1446a8',
  color2 text not null default '#0a2560',
  boton text not null default '#d4a64a',
  boton_texto text not null default '#1a1408',
  camiseta_url text not null,                                    -- PNG/WebP sin fondo
  fondo_url text,                                                -- escudo o mapa (opcional)
  fondo_tipo text not null default 'crest' check (fondo_tipo in ('crest', 'map')),
  datos jsonb not null default '[]'::jsonb,                      -- [[valor, título], ...] hasta 3
  creado timestamptz not null default now()
);
alter table public.inicio enable row level security;
grant select on public.inicio to anon, authenticated;
grant insert, update, delete on public.inicio to authenticated;

drop policy if exists "web ve inicio" on public.inicio;
create policy "web ve inicio" on public.inicio for select using (activo or public.es_admin());
drop policy if exists "admin crea inicio" on public.inicio;
create policy "admin crea inicio" on public.inicio for insert to authenticated with check (public.es_admin());
drop policy if exists "admin edita inicio" on public.inicio;
create policy "admin edita inicio" on public.inicio for update to authenticated using (public.es_admin()) with check (public.es_admin());
drop policy if exists "admin borra inicio" on public.inicio;
create policy "admin borra inicio" on public.inicio for delete to authenticated using (public.es_admin());

-- Carga inicial: las 4 diapositivas actuales (solo si la tabla está vacía)
insert into public.inicio (orden, big, etiqueta, nombre, detalle, marca, tipo, color1, color2, boton, boton_texto, camiseta_url, fondo_url, fondo_tipo, datos)
select * from (values
  (0, 'River', 'River Plate · Titular', 'Camiseta River titular', 'Titular · Consultá talles', 'adidas', 'Camiseta titular', '#d4152b', '#8e0b1b', '#d4152b', '#fff', 'https://eln1c0m4x.github.io/Nya_Futbol/img/hero/river.webp', 'https://eln1c0m4x.github.io/Nya_Futbol/img/hero/wm-river.webp', 'crest', '[["1901","Fundación"],["El Millonario","Apodo"],["Argentina","País"]]'::jsonb),
  (1, 'Boca', 'Boca Juniors · Titular', 'Camiseta Boca titular', 'Titular · Consultá talles', 'adidas', 'Camiseta titular', '#1446a8', '#0a2560', '#f2b705', '#0a2560', 'https://eln1c0m4x.github.io/Nya_Futbol/img/hero/boca.webp', 'https://eln1c0m4x.github.io/Nya_Futbol/img/hero/wm-boca.webp', 'crest', '[["1905","Fundación"],["Xeneize","Apodo"],["Argentina","País"]]'::jsonb),
  (2, 'Argentina', 'Selección Argentina', 'Camiseta Argentina titular', 'Tres estrellas · Consultá talles', 'adidas', 'Camiseta titular', '#6cb2e6', '#2f7fbf', '#6cb2e6', '#0b1d33', 'https://eln1c0m4x.github.io/Nya_Futbol/img/hero/argentina.webp', 'https://eln1c0m4x.github.io/Nya_Futbol/img/hero/wm-argentina.webp', 'map', '[["3","Copas del Mundo"],["La Albiceleste","Apodo"],["1893","AFA fundada"]]'::jsonb),
  (3, 'Madrid', 'Real Madrid · Titular', 'Camiseta Real Madrid titular', 'Titular · Consultá talles', 'adidas', 'Camiseta titular', '#2a2f5c', '#0e1130', '#d4a64a', '#1a1408', 'https://eln1c0m4x.github.io/Nya_Futbol/img/hero/madrid.webp', 'https://eln1c0m4x.github.io/Nya_Futbol/img/hero/wm-spain.webp', 'map', '[["1902","Fundación"],["Los Blancos","Apodo"],["España","País"]]'::jsonb)
) v
where not exists (select 1 from public.inicio);

-- 8) Clientes NYA: fotos, historias y frases del carrusel (se editan desde el panel, pestaña Clientes)
create table if not exists public.clientes (
  id uuid primary key default gen_random_uuid(),
  orden integer not null default 0,
  activo boolean not null default true,
  tipo text not null default 'historia' check (tipo in ('foto', 'historia', 'texto')),
  img_url text,                       -- foto u historia (vacío si es texto)
  alt text not null default '',       -- descripción de la foto
  texto text not null default '',     -- frase del cliente (tipo texto)
  autor text not null default '',
  fuente text not null default '',
  creado timestamptz not null default now(),
  check (tipo = 'texto' or img_url is not null)
);
alter table public.clientes enable row level security;
grant select on public.clientes to anon, authenticated;
grant insert, update, delete on public.clientes to authenticated;

drop policy if exists "web ve clientes" on public.clientes;
create policy "web ve clientes" on public.clientes for select using (activo or public.es_admin());
drop policy if exists "admin crea clientes" on public.clientes;
create policy "admin crea clientes" on public.clientes for insert to authenticated with check (public.es_admin());
drop policy if exists "admin edita clientes" on public.clientes;
create policy "admin edita clientes" on public.clientes for update to authenticated using (public.es_admin()) with check (public.es_admin());
drop policy if exists "admin borra clientes" on public.clientes;
create policy "admin borra clientes" on public.clientes for delete to authenticated using (public.es_admin());

-- Carga inicial: lo que hoy muestra la web (solo si la tabla está vacía)
insert into public.clientes (orden, tipo, img_url, alt, texto, autor, fuente)
select * from (values
  (0, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-01.webp', 'Camiseta retro de River de un cliente', '', '', ''),
  (1, 'foto', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-02.webp', 'Cliente con camisetas del Milan', '', '', ''),
  (2, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-03.webp', 'Camisetas del Liverpool de un cliente', '', '', ''),
  (3, 'texto', null, '', 'Un lujo amigo', '@ezequielgomez.23', 'Historia en Instagram'),
  (4, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-04.webp', 'Camiseta retro de Boca de un cliente', '', '', ''),
  (5, 'foto', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-05.webp', 'Cliente con la camiseta de Alemania', '', '', ''),
  (6, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-06.webp', 'Camisetas de River de un cliente', '', '', ''),
  (7, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-07.webp', 'Camisetas de Brasil y Barcelona de un cliente', '', '', ''),
  (8, 'foto', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-08.webp', 'Cliente con la camiseta de Boca', '', '', ''),
  (9, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-09.webp', 'Camisetas de un cliente', '', '', ''),
  (10, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-10.webp', 'Camiseta del Real Madrid de un cliente', '', '', ''),
  (11, 'foto', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-11.webp', 'Cliente con la camiseta de Brasil', '', '', ''),
  (12, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-12.webp', 'Campera de River de un cliente', '', '', ''),
  (13, 'texto', null, '', 'Gracias como siempre amigo', '@gabiromerol10', 'Historia en Instagram'),
  (14, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-13.webp', 'Clienta con la camiseta del Manchester United', '', '', ''),
  (15, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-14.webp', 'Camiseta del Santos de un cliente', '', '', ''),
  (16, 'foto', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-15.webp', 'Cliente con la camiseta de San Lorenzo', '', '', ''),
  (17, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-16.webp', 'Camiseta de River de un cliente', '', '', ''),
  (18, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-17.webp', 'Campera de Boca de un cliente', '', '', ''),
  (19, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-18.webp', 'Camiseta de un cliente', '', '', ''),
  (20, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-19.webp', 'Camiseta de River de un cliente', '', '', ''),
  (21, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-20.webp', 'Camisetas retro de un cliente', '', '', ''),
  (22, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-21.webp', 'Camisetas de un cliente', '', '', ''),
  (23, 'texto', null, '', 'Que bestialidad esa de River 😍🔥', '@ezfon1980', 'Comentario en Instagram'),
  (24, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-22.webp', 'Camiseta del Chelsea de un cliente', '', '', ''),
  (25, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-23.webp', 'Campera de Boca de un cliente', '', '', ''),
  (26, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-24.webp', 'Camiseta de un cliente', '', '', ''),
  (27, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-25.webp', 'Camiseta de un cliente', '', '', ''),
  (28, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-26.webp', 'Camiseta de un cliente', '', '', ''),
  (29, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-27.webp', 'Camiseta de River de un cliente', '', '', ''),
  (30, 'historia', 'https://eln1c0m4x.github.io/Nya_Futbol/img/clientes/cliente-28.webp', 'Conjunto de un cliente', '', '', '')
) v
where not exists (select 1 from public.clientes);

-- 9) Filtros propios: valores por producto para los filtros que se crean desde el panel
--    (la lista de filtros y cuáles se muestran se guarda en ajustes, clave "filtros", como JSON)
alter table public.productos add column if not exists extras jsonb not null default '{}'::jsonb;

-- 10) Gestión, parte 1: datos internos de cada producto (NO visibles en la web)
--     costo, código (SKU) y stock mínimo para la alerta. Solo el panel los lee.
create table if not exists public.productos_costos (
  producto_id uuid primary key references public.productos (id) on delete cascade,
  costo integer check (costo is null or costo >= 0),          -- en pesos; vacío = sin cargar
  sku text check (sku is null or char_length(sku) <= 40),
  stock_minimo integer not null default 2 check (stock_minimo >= 0),
  actualizado timestamptz not null default now()
);
alter table public.productos_costos enable row level security;
revoke all on public.productos_costos from anon;
grant select, insert, update, delete on public.productos_costos to authenticated;
drop policy if exists "admin ve costos" on public.productos_costos;
create policy "admin ve costos" on public.productos_costos for select to authenticated using (public.es_admin());
drop policy if exists "admin crea costos" on public.productos_costos;
create policy "admin crea costos" on public.productos_costos for insert to authenticated with check (public.es_admin());
drop policy if exists "admin edita costos" on public.productos_costos;
create policy "admin edita costos" on public.productos_costos for update to authenticated using (public.es_admin()) with check (public.es_admin());
drop policy if exists "admin borra costos" on public.productos_costos;
create policy "admin borra costos" on public.productos_costos for delete to authenticated using (public.es_admin());

-- 11) Pedidos del carrito de la web
--     La web solo puede AGREGAR pedidos (nunca leerlos, cambiarlos ni borrarlos).
--     El panel los ve en la pestaña Pedidos y cambia su estado.
create table if not exists public.pedidos (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique check (codigo ~ '^NYA-[A-Z0-9]{5}$'),     -- va en el mensaje de WhatsApp
  creado timestamptz not null default now(),
  estado text not null default 'nuevo'
    check (estado in ('nuevo', 'pendiente_pago', 'pagado', 'enviado', 'entregado', 'cancelado')),
  canal text not null default 'web' check (canal in ('web', 'whatsapp', 'local')),
  nombre text not null check (char_length(nombre) between 2 and 80),
  entrega text not null default 'retiro' check (entrega in ('retiro', 'envio')),
  pago text not null default 'transferencia' check (pago in ('transferencia', 'otro', 'mercadopago', 'efectivo', 'tarjeta')),
  items jsonb not null check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) between 1 and 30 and pg_column_size(items) < 8000),
  total integer check (total is null or total >= 0),                    -- lo que vio el cliente; se confirma en el panel
  nota text not null default '' check (char_length(nota) <= 500),
  actualizado timestamptz not null default now()
);
alter table public.pedidos enable row level security;
revoke all on public.pedidos from anon;
grant insert (codigo, nombre, entrega, pago, items, total) on public.pedidos to anon;
grant select, insert, update, delete on public.pedidos to authenticated;

drop policy if exists "web crea pedidos" on public.pedidos;
create policy "web crea pedidos" on public.pedidos for insert to anon
  with check (estado = 'nuevo' and canal = 'web');
drop policy if exists "admin ve pedidos" on public.pedidos;
create policy "admin ve pedidos" on public.pedidos for select to authenticated using (public.es_admin());
drop policy if exists "admin crea pedidos" on public.pedidos;
create policy "admin crea pedidos" on public.pedidos for insert to authenticated with check (public.es_admin());
drop policy if exists "admin edita pedidos" on public.pedidos;
create policy "admin edita pedidos" on public.pedidos for update to authenticated using (public.es_admin()) with check (public.es_admin());
drop policy if exists "admin borra pedidos" on public.pedidos;
create policy "admin borra pedidos" on public.pedidos for delete to authenticated using (public.es_admin());
create index if not exists pedidos_creado on public.pedidos (creado desc);

-- 12) Movimientos de stock + descuento automático al pagar un pedido
--     El stock por talle sigue viviendo en productos.talles (lo que lee la web).
--     Cada cambio queda en movimientos, que NO se editan ni se borran desde el panel.
create table if not exists public.movimientos (
  id bigint generated always as identity primary key,
  creado timestamptz not null default now(),
  producto_id uuid not null references public.productos (id) on delete cascade,
  talle text not null,
  cantidad integer not null check (cantidad <> 0),         -- + entra, - sale
  stock_despues integer not null,
  tipo text not null check (tipo in ('venta', 'devolucion', 'entrada', 'ajuste', 'perdida', 'regalo')),
  pedido_id uuid references public.pedidos (id) on delete set null,
  usuario uuid default auth.uid(),
  nota text not null default ''
);
alter table public.movimientos enable row level security;
revoke all on public.movimientos from anon;
grant select on public.movimientos to authenticated;            -- escribir solo por las funciones de abajo
drop policy if exists "admin ve movimientos" on public.movimientos;
create policy "admin ve movimientos" on public.movimientos for select to authenticated using (public.es_admin());
create index if not exists movimientos_producto on public.movimientos (producto_id, creado desc);
create index if not exists movimientos_pedido on public.movimientos (pedido_id);

alter table public.pedidos add column if not exists stock_descontado boolean not null default false;

-- Cambia el estado de un pedido y mueve el stock en una sola operación.
-- Pagado / Enviado / Entregado => descuenta (si no estaba descontado).
-- Nuevo / Esperando pago / Cancelado => devuelve lo que se había descontado.
-- Productos sin stock cargado para ese talle se saltean (se informan en "sin_stock").
create or replace function public.pedido_cambiar_estado(p_id uuid, p_estado text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  ped public.pedidos;
  it jsonb;
  prod public.productos;
  pid uuid;
  talle text;
  q integer;
  actual integer;
  descontar boolean := p_estado in ('pagado', 'enviado', 'entregado');
  hechos jsonb := '[]'::jsonb;
  saltados jsonb := '[]'::jsonb;
  m record;
begin
  if not public.es_admin() then raise exception 'Sin permiso'; end if;
  if p_estado not in ('nuevo', 'pendiente_pago', 'pagado', 'enviado', 'entregado', 'cancelado') then
    raise exception 'Estado inválido';
  end if;
  select * into ped from public.pedidos where id = p_id for update;
  if not found then raise exception 'No existe el pedido'; end if;

  if descontar and not ped.stock_descontado then
    for it in select * from jsonb_array_elements(ped.items) loop
      talle := it->>'talle';
      q := greatest(coalesce((it->>'q')::int, 0), 0);
      if q = 0 or coalesce(it->>'id', '') !~ '^[0-9a-f-]{36}$' then
        saltados := saltados || jsonb_build_object('nombre', it->>'nombre', 'talle', talle); continue;
      end if;
      pid := (it->>'id')::uuid;
      select * into prod from public.productos where id = pid for update;
      if not found or not (prod.talles ? talle) then
        saltados := saltados || jsonb_build_object('nombre', it->>'nombre', 'talle', talle); continue;
      end if;
      actual := coalesce((prod.talles->>talle)::int, 0);
      if actual < q then
        raise exception 'No hay stock suficiente: % talle % (pedido %, quedan %)', prod.nombre, talle, q, actual;
      end if;
      update public.productos set talles = jsonb_set(talles, array[talle], to_jsonb(actual - q)) where id = pid;
      insert into public.movimientos (producto_id, talle, cantidad, stock_despues, tipo, pedido_id, nota)
        values (pid, talle, -q, actual - q, 'venta', ped.id, 'Pedido ' || ped.codigo);
      hechos := hechos || jsonb_build_object('nombre', prod.nombre, 'talle', talle, 'q', -q);
    end loop;
    update public.pedidos set stock_descontado = true where id = ped.id;

  elsif not descontar and ped.stock_descontado then
    -- devuelve exactamente lo que se descontó para este pedido
    for m in select mv.producto_id, mv.talle, sum(mv.cantidad) as neto from public.movimientos mv
             where mv.pedido_id = ped.id group by mv.producto_id, mv.talle having sum(mv.cantidad) <> 0 loop
      select * into prod from public.productos where id = m.producto_id for update;
      if not found then continue; end if;
      actual := coalesce((prod.talles->>m.talle)::int, 0);
      update public.productos set talles = jsonb_set(talles, array[m.talle], to_jsonb(actual - m.neto)) where id = m.producto_id;
      insert into public.movimientos (producto_id, talle, cantidad, stock_despues, tipo, pedido_id, nota)
        values (m.producto_id, m.talle, -m.neto, actual - m.neto, 'devolucion', ped.id,
                'Pedido ' || ped.codigo || case when p_estado = 'cancelado' then ' cancelado' else ' vuelto a ' || p_estado end);
      hechos := hechos || jsonb_build_object('nombre', prod.nombre, 'talle', m.talle, 'q', -m.neto);
    end loop;
    update public.pedidos set stock_descontado = false where id = ped.id;
  end if;

  update public.pedidos set estado = p_estado, actualizado = now() where id = ped.id;
  return jsonb_build_object('movidos', hechos, 'sin_stock', saltados);
end $$;
revoke all on function public.pedido_cambiar_estado(uuid, text) from public, anon;
grant execute on function public.pedido_cambiar_estado(uuid, text) to authenticated;

-- 13) Carga rápida de stock desde el panel (y desde Editar)
--     Recibe el stock NUEVO por talle (ej. {"S":3,"M":5}; null quita el talle), calcula la diferencia con el actual,
--     actualiza productos.talles y registra un movimiento por cada talle que cambió.
create or replace function public.stock_ajustar(p_producto uuid, p_talles jsonb, p_tipo text, p_nota text default '')
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  prod public.productos;
  t text;
  nuevo integer;
  actual integer;
  hechos jsonb := '[]'::jsonb;
begin
  if not public.es_admin() then raise exception 'Sin permiso'; end if;
  if p_tipo not in ('entrada', 'ajuste', 'perdida', 'regalo') then raise exception 'Motivo inválido'; end if;
  if jsonb_typeof(p_talles) <> 'object' then raise exception 'Datos inválidos'; end if;
  select * into prod from public.productos where id = p_producto for update;
  if not found then raise exception 'No existe el producto'; end if;

  for t in select jsonb_object_keys(p_talles) loop
    if char_length(t) > 10 then raise exception 'Talle inválido'; end if;
    -- null = dejar de manejar ese talle: se quita y, si tenía unidades, queda registrado
    if jsonb_typeof(p_talles->t) = 'null' then
      if coalesce(prod.talles, '{}'::jsonb) ? t then
        actual := coalesce((prod.talles->>t)::int, 0);
        prod.talles := prod.talles - t;
        if actual <> 0 then
          insert into public.movimientos (producto_id, talle, cantidad, stock_despues, tipo, nota)
            values (prod.id, t, -actual, 0, p_tipo, left(trim(coalesce(p_nota, '') || ' (talle quitado)'), 200));
          hechos := hechos || jsonb_build_object('talle', t, 'q', -actual);
        end if;
      end if;
      continue;
    end if;
    nuevo := (p_talles->>t)::int;
    if nuevo is null or nuevo < 0 or nuevo > 9999 then raise exception 'Cantidad inválida para %', t; end if;
    actual := coalesce((prod.talles->>t)::int, 0);
    prod.talles := jsonb_set(coalesce(prod.talles, '{}'::jsonb), array[t], to_jsonb(nuevo));
    if nuevo <> actual then
      insert into public.movimientos (producto_id, talle, cantidad, stock_despues, tipo, nota)
        values (prod.id, t, nuevo - actual, nuevo, p_tipo, left(coalesce(p_nota, ''), 200));
      hechos := hechos || jsonb_build_object('talle', t, 'q', nuevo - actual);
    end if;
  end loop;
  update public.productos set talles = prod.talles where id = prod.id;
  return jsonb_build_object('movidos', hechos, 'talles', prod.talles);
end $$;
revoke all on function public.stock_ajustar(uuid, jsonb, text, text) from public, anon;
grant execute on function public.stock_ajustar(uuid, jsonb, text, text) to authenticated;

-- 14) Gastos (para la caja: compras a proveedores, envíos, alquiler, etc.). Solo el panel.
create table if not exists public.gastos (
  id uuid primary key default gen_random_uuid(),
  fecha date not null default (now() at time zone 'America/Argentina/Buenos_Aires')::date,
  concepto text not null check (char_length(concepto) between 2 and 120),
  categoria text not null default 'otros' check (categoria in ('mercaderia', 'envios', 'alquiler', 'servicios', 'publicidad', 'sueldos', 'impuestos', 'comisiones', 'otros')),
  monto integer not null check (monto > 0 and monto <= 100000000),
  medio text not null default 'efectivo' check (medio in ('efectivo', 'transferencia', 'mercadopago', 'tarjeta', 'otro')),
  proveedor text not null default '' check (char_length(proveedor) <= 80),
  nota text not null default '' check (char_length(nota) <= 300),
  creado timestamptz not null default now(),
  usuario uuid default auth.uid()
);
alter table public.gastos enable row level security;
revoke all on public.gastos from anon;
grant select, insert, update, delete on public.gastos to authenticated;
drop policy if exists "admin ve gastos" on public.gastos;
drop policy if exists "admin crea gastos" on public.gastos;
drop policy if exists "admin edita gastos" on public.gastos;
drop policy if exists "admin borra gastos" on public.gastos;
create policy "admin ve gastos" on public.gastos for select to authenticated using (public.es_admin());
create policy "admin crea gastos" on public.gastos for insert to authenticated with check (public.es_admin());
create policy "admin edita gastos" on public.gastos for update to authenticated using (public.es_admin()) with check (public.es_admin());
create policy "admin borra gastos" on public.gastos for delete to authenticated using (public.es_admin());
create index if not exists gastos_fecha on public.gastos (fecha desc);


-- 15) Mercado Pago (Checkout Pro) — ver supabase/MERCADOPAGO.md
--     La lógica de stock pasa a una función interna que usan el panel (con chequeo de admin)
--     y el aviso de pago de Mercado Pago (solo el servidor, con la service role).
alter table public.pedidos add column if not exists mp_preferencia text;
alter table public.pedidos add column if not exists mp_pago_id text;

create or replace function public.pedido_estado_interno(p_id uuid, p_estado text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  ped public.pedidos;
  it jsonb;
  prod public.productos;
  pid uuid;
  talle text;
  q integer;
  actual integer;
  descontar boolean := p_estado in ('pagado', 'enviado', 'entregado');
  hechos jsonb := '[]'::jsonb;
  saltados jsonb := '[]'::jsonb;
  m record;
begin
  if p_estado not in ('nuevo', 'pendiente_pago', 'pagado', 'enviado', 'entregado', 'cancelado') then
    raise exception 'Estado inválido';
  end if;
  select * into ped from public.pedidos where id = p_id for update;
  if not found then raise exception 'No existe el pedido'; end if;

  if descontar and not ped.stock_descontado then
    for it in select * from jsonb_array_elements(ped.items) loop
      talle := it->>'talle';
      q := greatest(coalesce((it->>'q')::int, 0), 0);
      if q = 0 or coalesce(it->>'id', '') !~ '^[0-9a-f-]{36}$' then
        saltados := saltados || jsonb_build_object('nombre', it->>'nombre', 'talle', talle); continue;
      end if;
      pid := (it->>'id')::uuid;
      select * into prod from public.productos where id = pid for update;
      if not found or not (prod.talles ? talle) then
        saltados := saltados || jsonb_build_object('nombre', it->>'nombre', 'talle', talle); continue;
      end if;
      actual := coalesce((prod.talles->>talle)::int, 0);
      if actual < q then
        raise exception 'No hay stock suficiente: % talle % (pedido %, quedan %)', prod.nombre, talle, q, actual;
      end if;
      update public.productos set talles = jsonb_set(talles, array[talle], to_jsonb(actual - q)) where id = pid;
      insert into public.movimientos (producto_id, talle, cantidad, stock_despues, tipo, pedido_id, nota)
        values (pid, talle, -q, actual - q, 'venta', ped.id, 'Pedido ' || ped.codigo);
      hechos := hechos || jsonb_build_object('nombre', prod.nombre, 'talle', talle, 'q', -q);
    end loop;
    update public.pedidos set stock_descontado = true where id = ped.id;

  elsif not descontar and ped.stock_descontado then
    -- devuelve exactamente lo que se descontó para este pedido
    for m in select mv.producto_id, mv.talle, sum(mv.cantidad) as neto from public.movimientos mv
             where mv.pedido_id = ped.id group by mv.producto_id, mv.talle having sum(mv.cantidad) <> 0 loop
      select * into prod from public.productos where id = m.producto_id for update;
      if not found then continue; end if;
      actual := coalesce((prod.talles->>m.talle)::int, 0);
      update public.productos set talles = jsonb_set(talles, array[m.talle], to_jsonb(actual - m.neto)) where id = m.producto_id;
      insert into public.movimientos (producto_id, talle, cantidad, stock_despues, tipo, pedido_id, nota)
        values (m.producto_id, m.talle, -m.neto, actual - m.neto, 'devolucion', ped.id,
                'Pedido ' || ped.codigo || case when p_estado = 'cancelado' then ' cancelado' else ' vuelto a ' || p_estado end);
      hechos := hechos || jsonb_build_object('nombre', prod.nombre, 'talle', m.talle, 'q', -m.neto);
    end loop;
    update public.pedidos set stock_descontado = false where id = ped.id;
  end if;

  update public.pedidos set estado = p_estado, actualizado = now() where id = ped.id;
  return jsonb_build_object('movidos', hechos, 'sin_stock', saltados);
end $$;
revoke all on function public.pedido_estado_interno(uuid, text) from public, anon, authenticated;

create or replace function public.pedido_cambiar_estado(p_id uuid, p_estado text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
begin
  if not public.es_admin() then raise exception 'Sin permiso'; end if;
  return public.pedido_estado_interno(p_id, p_estado);
end $$;
revoke all on function public.pedido_cambiar_estado(uuid, text) from public, anon;
grant execute on function public.pedido_cambiar_estado(uuid, text) to authenticated;

-- La llama solo la función mp-webhook (service role) con datos que ella misma consultó a Mercado Pago.
create or replace function public.pedido_pago_mp(p_codigo text, p_pago_id text, p_estado_mp text, p_monto numeric)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  ped public.pedidos;
begin
  select * into ped from public.pedidos where codigo = p_codigo for update;
  if not found then return 'sin_pedido'; end if;
  update public.pedidos set mp_pago_id = p_pago_id, actualizado = now() where id = ped.id;
  if p_estado_mp <> 'approved' then
    return 'estado_' || p_estado_mp;              -- pendiente, rechazado, etc.: no cambia nada más
  end if;
  if ped.estado in ('pagado', 'enviado', 'entregado') then return 'ya_pagado'; end if;
  if ped.total is null or p_monto + 0.5 < ped.total then
    update public.pedidos set nota = left(nota || ' [MP aprobó $' || p_monto || ' pero el total es $' || coalesce(ped.total::text, '?') || ': revisar]', 500) where id = ped.id;
    return 'monto_distinto';
  end if;
  begin
    perform public.pedido_estado_interno(ped.id, 'pagado');
  exception when others then
    -- Pagó pero ya no hay stock (otra venta se adelantó): queda pagado y marcado para revisar
    update public.pedidos set estado = 'pagado', actualizado = now(),
      nota = left(nota || ' [Pagado por MP pero no se pudo descontar stock: ' || sqlerrm || ']', 500) where id = ped.id;
    return 'pagado_sin_stock';
  end;
  return 'pagado';
end $$;
revoke all on function public.pedido_pago_mp(text, text, text, numeric) from public, anon, authenticated;
grant execute on function public.pedido_pago_mp(text, text, text, numeric) to service_role;
