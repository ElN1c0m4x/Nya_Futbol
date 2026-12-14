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
