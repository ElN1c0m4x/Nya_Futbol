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
