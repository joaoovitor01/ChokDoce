create table if not exists public.pendencias_fornecedores (
  id uuid primary key default gen_random_uuid(),
  fornecedor text not null
    check (char_length(btrim(fornecedor)) between 1 and 120),
  valor_devido numeric(14, 2) not null
    check (valor_devido > 0),
  descricao text not null
    check (char_length(btrim(descricao)) between 1 and 500),
  status text not null default 'aberto'
    check (status in ('aberto', 'quitado')),
  created_at timestamptz not null default now(),
  user_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  legacy_id text,
  constraint pendencias_fornecedores_user_legacy_id_key
    unique (legacy_id)
);

create table if not exists public.usuarios_autorizados (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

create index if not exists pendencias_fornecedores_user_status_created_idx
  on public.pendencias_fornecedores (user_id, status, created_at desc);

alter table public.pendencias_fornecedores enable row level security;
alter table public.usuarios_autorizados enable row level security;

revoke all on table public.pendencias_fornecedores from public, anon;
revoke all on table public.usuarios_autorizados
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.pendencias_fornecedores to authenticated;
grant select on table public.usuarios_autorizados to authenticated;

drop policy if exists "Users read own authorization"
  on public.usuarios_autorizados;
create policy "Users read own authorization"
  on public.usuarios_autorizados
  for select
  to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Users read own supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users read supplier debts"
  on public.pendencias_fornecedores;
create policy "Authenticated users read supplier debts"
  on public.pendencias_fornecedores
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.usuarios_autorizados authorized
      where authorized.user_id = (select auth.uid())
    )
  );

drop policy if exists "Users create own supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users create supplier debts"
  on public.pendencias_fornecedores;
create policy "Authenticated users create supplier debts"
  on public.pendencias_fornecedores
  for insert
  to authenticated
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1
      from public.usuarios_autorizados authorized
      where authorized.user_id = (select auth.uid())
    )
  );

drop policy if exists "Authenticated users update supplier debts"
  on public.pendencias_fornecedores;
create policy "Authenticated users update supplier debts"
  on public.pendencias_fornecedores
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

drop policy if exists "Users delete own supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users delete supplier debts"
  on public.pendencias_fornecedores;
create policy "Authenticated users delete supplier debts"
  on public.pendencias_fornecedores
  for delete
  to authenticated
  using (
    exists (
      select 1
      from public.usuarios_autorizados authorized
      where authorized.user_id = (select auth.uid())
    )
  );

create or replace function public.pendencias_fornecedores_set_metadata()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.user_id := auth.uid();
    new.created_at := pg_catalog.now();
  else
    new.user_id := old.user_id;
    new.created_at := old.created_at;
  end if;
  return new;
end;
$$;

revoke all on function public.pendencias_fornecedores_set_metadata()
  from public, anon, authenticated;

drop trigger if exists pendencias_fornecedores_set_metadata
  on public.pendencias_fornecedores;
create trigger pendencias_fornecedores_set_metadata
  before insert or update on public.pendencias_fornecedores
  for each row
  execute function public.pendencias_fornecedores_set_metadata();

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
      and tablename = 'pendencias_fornecedores'
  ) then
    alter publication supabase_realtime
      add table public.pendencias_fornecedores;
  end if;
end;
$$;

-- After creating an authorized user in Authentication > Users, grant access:
-- insert into public.usuarios_autorizados (user_id)
-- select id from auth.users where email = 'usuario@exemplo.com'
-- on conflict (user_id) do nothing;
