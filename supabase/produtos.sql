create table if not exists public.produtos (
  id uuid primary key default gen_random_uuid(),
  code text not null default '',
  name text not null
    check (char_length(btrim(name)) between 1 and 200),
  supplier text not null default '',
  cost numeric(14, 2) not null default 0
    check (cost >= 0),
  price numeric(14, 2) not null default 0
    check (price >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists produtos_code_unique_idx
  on public.produtos (code)
  where code <> '';

create unique index if not exists produtos_name_unique_idx
  on public.produtos (lower(btrim(name)));

create index if not exists produtos_name_idx
  on public.produtos (name);

alter table public.produtos enable row level security;

revoke all on table public.produtos from public, anon;
grant select, insert, update, delete on table public.produtos to authenticated;

drop policy if exists "Authorized users read products"
  on public.produtos;
create policy "Authorized users read products"
  on public.produtos
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.usuarios_autorizados authorized
      where authorized.user_id = (select auth.uid())
    )
  );

drop policy if exists "Authorized users create products"
  on public.produtos;
create policy "Authorized users create products"
  on public.produtos
  for insert
  to authenticated
  with check (
    exists (
      select 1
      from public.usuarios_autorizados authorized
      where authorized.user_id = (select auth.uid())
    )
  );

drop policy if exists "Authorized users update products"
  on public.produtos;
create policy "Authorized users update products"
  on public.produtos
  for update
  to authenticated
  using (
    exists (
      select 1
      from public.usuarios_autorizados authorized
      where authorized.user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1
      from public.usuarios_autorizados authorized
      where authorized.user_id = (select auth.uid())
    )
  );

drop policy if exists "Authorized users delete products"
  on public.produtos;
create policy "Authorized users delete products"
  on public.produtos
  for delete
  to authenticated
  using (
    exists (
      select 1
      from public.usuarios_autorizados authorized
      where authorized.user_id = (select auth.uid())
    )
  );

create or replace function public.produtos_set_timestamps()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := pg_catalog.now();
  else
    new.created_at := old.created_at;
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.produtos_set_timestamps()
  from public, anon, authenticated;

drop trigger if exists produtos_set_timestamps
  on public.produtos;
create trigger produtos_set_timestamps
  before insert or update on public.produtos
  for each row
  execute function public.produtos_set_timestamps();

do $$
begin
  if not exists (
    select 1
    from pg_catalog.pg_publication
    where pubname = 'supabase_realtime'
  ) then
    create publication supabase_realtime;
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'produtos'
  ) then
    alter publication supabase_realtime
      add table public.produtos;
  end if;
end;
$$;
