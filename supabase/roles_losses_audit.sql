create table if not exists public.perfis_usuarios (
  user_id uuid primary key references auth.users (id) on delete cascade,
  nome text not null,
  email text not null,
  role text not null default 'atendente'
    check (role in ('atendente', 'gerente', 'administrador')),
  ativo boolean not null default false,
  must_change_password boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.lojas (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  codigo text not null unique,
  ativo boolean not null default true,
  perda_informada numeric(14, 2) not null default 0
    check (perda_informada >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.produtos
  add column if not exists ativo boolean not null default true,
  add column if not exists created_by uuid references auth.users (id) on delete set null;

create table if not exists public.perdas (
  id uuid primary key default gen_random_uuid(),
  data_ocorrencia date not null default current_date,
  loja_id uuid not null references public.lojas (id) on delete restrict,
  pedido_id uuid,
  produto_id uuid references public.produtos (id) on delete set null,
  produto_nome text not null,
  codigo text not null default '',
  fornecedor text not null default '',
  quantidade numeric(14, 3) not null check (quantidade > 0),
  valor_unitario numeric(14, 2) not null default 0
    check (valor_unitario >= 0),
  valor_total numeric(16, 2)
    generated always as (round(quantidade * valor_unitario, 2)) stored,
  motivo text not null,
  descricao text not null default '',
  responsavel_id uuid references auth.users (id) on delete set null,
  legacy_id text unique,
  deleted_at timestamptz,
  delete_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.pedidos (
  id uuid primary key default gen_random_uuid(),
  numero text not null unique,
  data date,
  fornecedor text not null default '',
  loja_id uuid references public.lojas (id) on delete set null,
  valor numeric(14, 2) not null default 0 check (valor >= 0),
  ativo boolean not null default true,
  legacy_id text unique,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

do $$
begin
  if not exists (
    select 1
    from pg_catalog.pg_constraint
    where conname = 'perdas_pedido_id_fkey'
      and conrelid = 'public.perdas'::regclass
  ) then
    alter table public.perdas
      add constraint perdas_pedido_id_fkey
      foreign key (pedido_id) references public.pedidos (id) on delete set null;
  end if;
end;
$$;

create table if not exists public.tipos_avaria (
  id uuid primary key default gen_random_uuid(),
  nome text not null unique,
  ativo boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.estoque_movimentacoes (
  id uuid primary key default gen_random_uuid(),
  loja_id uuid not null references public.lojas (id) on delete restrict,
  produto_id uuid not null references public.produtos (id) on delete restrict,
  tipo text not null check (tipo in ('entrada', 'saida', 'ajuste')),
  quantidade_delta numeric(14, 3) not null check (quantidade_delta <> 0),
  descricao text not null default '',
  responsavel_id uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.configuracoes (
  chave text primary key,
  valor jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null
);

create table if not exists public.logs_atividades (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete set null,
  actor_email text,
  actor_name text,
  acao text not null,
  modulo text not null,
  descricao text not null default '',
  dados_anteriores jsonb,
  dados_novos jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.sessoes_usuarios (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete set null,
  actor_email text not null,
  login_at timestamptz not null default now(),
  logout_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists perfis_usuarios_role_active_idx
  on public.perfis_usuarios (role, ativo);
create index if not exists perdas_loja_created_idx
  on public.perdas (loja_id, created_at desc)
  where deleted_at is null;
create index if not exists perdas_product_created_idx
  on public.perdas (produto_id, created_at desc)
  where deleted_at is null;
create index if not exists logs_atividades_created_idx
  on public.logs_atividades (created_at desc);
create index if not exists logs_atividades_user_created_idx
  on public.logs_atividades (user_id, created_at desc);
create index if not exists sessoes_usuarios_user_login_idx
  on public.sessoes_usuarios (user_id, login_at desc);
create index if not exists estoque_movimentacoes_loja_product_idx
  on public.estoque_movimentacoes (loja_id, produto_id, created_at desc);

insert into public.lojas (nome, codigo) values
  ('Loja 01', 'loja_01'),
  ('Loja 02', 'loja_02'),
  ('Loja 03', 'loja_03'),
  ('Loja 04', 'loja_04'),
  ('Loja 05', 'loja_05'),
  ('Centro de Distribuição (CD)', 'cd')
on conflict (codigo) do nothing;

insert into public.tipos_avaria (nome) values
  ('Vencimento'),
  ('Amassados'),
  ('Embalagem rasgada'),
  ('Vazando/estourado')
on conflict (nome) do nothing;

create or replace function public.current_user_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select profile.role
  from public.perfis_usuarios profile
  where profile.user_id = (select auth.uid())
    and profile.ativo
$$;

create or replace function public.is_active_user()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_user_role() is not null
$$;

create or replace function public.has_any_role(allowed_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_user_role() = any (allowed_roles)
$$;

revoke all on function public.current_user_role() from public, anon;
revoke all on function public.is_active_user() from public, anon;
revoke all on function public.has_any_role(text[]) from public, anon;
grant execute on function public.current_user_role() to authenticated;
grant execute on function public.is_active_user() to authenticated;
grant execute on function public.has_any_role(text[]) to authenticated;

create or replace function public.create_inactive_user_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.perfis_usuarios (user_id, nome, email, role, ativo)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data ->> 'full_name', ''), split_part(new.email, '@', 1)),
    lower(new.email),
    'atendente',
    false
  )
  on conflict (user_id) do nothing;
  return new;
end;
$$;

revoke all on function public.create_inactive_user_profile()
  from public, anon, authenticated;
drop trigger if exists auth_user_create_profile on auth.users;
create trigger auth_user_create_profile
  after insert on auth.users
  for each row
  execute function public.create_inactive_user_profile();

insert into public.perfis_usuarios (user_id, nome, email, role, ativo)
select
  users.id,
  case lower(users.email)
    when 'joaojoaovitor093@gmail.com' then 'João Vitor'
    when 'joaollopes71@gmail.com' then 'João Lopes'
  end,
  lower(users.email),
  'administrador',
  true
from auth.users users
where lower(users.email) in (
  'joaojoaovitor093@gmail.com',
  'joaollopes71@gmail.com'
)
and exists (
  select 1
  from public.usuarios_autorizados authorized
  where authorized.user_id = users.id
)
on conflict (user_id) do update
set nome = excluded.nome,
    email = excluded.email,
    role = excluded.role,
    ativo = true,
    updated_at = now();

create or replace function public.profiles_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if old.user_id = (select auth.uid())
      and (new.role <> old.role or new.ativo <> old.ativo) then
      raise exception 'Você não pode alterar seu próprio perfil de acesso';
    end if;
    new.created_at := old.created_at;
  end if;
  new.email := lower(btrim(new.email));
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.profiles_set_metadata()
  from public, anon, authenticated;
drop trigger if exists profiles_set_metadata on public.perfis_usuarios;
create trigger profiles_set_metadata
  before update on public.perfis_usuarios
  for each row
  execute function public.profiles_set_metadata();

create or replace function public.products_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := (select auth.uid());
    new.created_at := pg_catalog.now();
  else
    new.created_by := old.created_by;
    new.created_at := old.created_at;
    if old.ativo and not new.ativo
      and public.current_user_role() <> 'administrador' then
      raise exception 'Somente administradores podem arquivar produtos';
    end if;
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.products_set_metadata()
  from public, anon, authenticated;
drop trigger if exists produtos_set_metadata on public.produtos;
create trigger produtos_set_metadata
  before insert or update on public.produtos
  for each row
  execute function public.products_set_metadata();

create or replace function public.perdas_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.responsavel_id := (select auth.uid());
    new.created_at := pg_catalog.now();
  else
    new.responsavel_id := old.responsavel_id;
    new.created_at := old.created_at;
    if old.deleted_at is null and new.deleted_at is not null then
      if public.current_user_role() <> 'administrador' then
        raise exception 'Somente administradores podem excluir ocorrências';
      end if;
      if char_length(btrim(coalesce(new.delete_reason, ''))) < 5 then
        raise exception 'Informe uma justificativa de pelo menos 5 caracteres';
      end if;
    end if;
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.perdas_set_metadata()
  from public, anon, authenticated;
drop trigger if exists perdas_set_metadata on public.perdas;
create trigger perdas_set_metadata
  before insert or update on public.perdas
  for each row
  execute function public.perdas_set_metadata();

create or replace function public.orders_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := (select auth.uid());
    new.created_at := pg_catalog.now();
  else
    new.created_by := old.created_by;
    new.created_at := old.created_at;
    if old.ativo and not new.ativo
      and public.current_user_role() <> 'administrador' then
      raise exception 'Somente administradores podem arquivar pedidos';
    end if;
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.orders_set_metadata()
  from public, anon, authenticated;
drop trigger if exists pedidos_set_metadata on public.pedidos;
create trigger pedidos_set_metadata
  before insert or update on public.pedidos
  for each row
  execute function public.orders_set_metadata();

create or replace function public.stock_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.tipo = 'entrada' and new.quantidade_delta <= 0 then
    raise exception 'Entradas precisam ter quantidade positiva';
  end if;
  if new.tipo = 'saida' and new.quantidade_delta >= 0 then
    raise exception 'Saídas precisam ter quantidade negativa';
  end if;
  if new.tipo = 'ajuste'
    and public.current_user_role() not in ('gerente', 'administrador') then
    raise exception 'Ajustes de estoque exigem perfil de gerente';
  end if;
  new.responsavel_id := (select auth.uid());
  new.created_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.stock_set_metadata()
  from public, anon, authenticated;
drop trigger if exists estoque_set_metadata on public.estoque_movimentacoes;
create trigger estoque_set_metadata
  before insert on public.estoque_movimentacoes
  for each row
  execute function public.stock_set_metadata();

create or replace function public.config_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.updated_at := pg_catalog.now();
  new.updated_by := (select auth.uid());
  return new;
end;
$$;

revoke all on function public.config_set_metadata()
  from public, anon, authenticated;
drop trigger if exists configuracoes_set_metadata on public.configuracoes;
create trigger configuracoes_set_metadata
  before insert or update on public.configuracoes
  for each row
  execute function public.config_set_metadata();

create or replace function public.write_activity_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_data jsonb;
  new_data jsonb;
  actor_id uuid;
  action_name text;
  module_name text;
  actor_email_value text;
  actor_name_value text;
begin
  if tg_op <> 'INSERT' then old_data := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then new_data := to_jsonb(new); end if;
  actor_id := coalesce(
    (select auth.uid()),
    nullif(coalesce(new_data, old_data) ->> 'responsavel_id', '')::uuid,
    nullif(coalesce(new_data, old_data) ->> 'created_by', '')::uuid
  );
  action_name := lower(tg_op);
  if tg_table_name = 'perdas'
    and old_data ->> 'deleted_at' is null
    and new_data ->> 'deleted_at' is not null then
    action_name := 'exclusao';
  elsif tg_table_name in ('produtos', 'pedidos')
    and coalesce(old_data ->> 'ativo', 'true') = 'true'
    and new_data ->> 'ativo' = 'false' then
    action_name := 'arquivamento';
  end if;
  module_name := case tg_table_name
    when 'perdas' then 'perdas'
    when 'produtos' then 'produtos'
    when 'pedidos' then 'pedidos'
    when 'estoque_movimentacoes' then 'estoque'
    when 'pendencias_fornecedores' then 'fornecedores'
    when 'perfis_usuarios' then 'usuarios'
    when 'configuracoes' then 'configuracoes'
    else tg_table_name
  end;
  select profile.email, profile.nome
    into actor_email_value, actor_name_value
    from public.perfis_usuarios profile
    where profile.user_id = actor_id;
  insert into public.logs_atividades (
    user_id, actor_email, actor_name, acao, modulo, descricao,
    dados_anteriores, dados_novos
  )
  values (
    actor_id, actor_email_value, actor_name_value, action_name, module_name,
    module_name || ': ' || action_name, old_data, new_data
  );
  return null;
end;
$$;

revoke all on function public.write_activity_audit()
  from public, anon, authenticated;
drop trigger if exists perdas_activity_audit on public.perdas;
create trigger perdas_activity_audit
  after insert or update on public.perdas
  for each row execute function public.write_activity_audit();
drop trigger if exists produtos_activity_audit on public.produtos;
create trigger produtos_activity_audit
  after insert or update on public.produtos
  for each row execute function public.write_activity_audit();
drop trigger if exists pedidos_activity_audit on public.pedidos;
create trigger pedidos_activity_audit
  after insert or update on public.pedidos
  for each row execute function public.write_activity_audit();
drop trigger if exists estoque_activity_audit on public.estoque_movimentacoes;
create trigger estoque_activity_audit
  after insert on public.estoque_movimentacoes
  for each row execute function public.write_activity_audit();
drop trigger if exists fornecedores_activity_audit
  on public.pendencias_fornecedores;
create trigger fornecedores_activity_audit
  after insert or update or delete on public.pendencias_fornecedores
  for each row execute function public.write_activity_audit();
drop trigger if exists profiles_activity_audit on public.perfis_usuarios;
create trigger profiles_activity_audit
  after update on public.perfis_usuarios
  for each row execute function public.write_activity_audit();
drop trigger if exists lojas_activity_audit on public.lojas;
create trigger lojas_activity_audit
  after update on public.lojas
  for each row execute function public.write_activity_audit();
drop trigger if exists loss_types_activity_audit on public.tipos_avaria;
create trigger loss_types_activity_audit
  after insert or update on public.tipos_avaria
  for each row execute function public.write_activity_audit();
drop trigger if exists settings_activity_audit on public.configuracoes;
create trigger settings_activity_audit
  after insert or update on public.configuracoes
  for each row execute function public.write_activity_audit();

create or replace function public.begin_user_session()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_id uuid;
  actor_email_value text;
  actor_name_value text;
begin
  if not public.is_active_user() then
    raise exception 'Usuário inativo ou sem perfil autorizado';
  end if;
  select profile.email, profile.nome
    into actor_email_value, actor_name_value
    from public.perfis_usuarios profile
    where profile.user_id = (select auth.uid());
  insert into public.sessoes_usuarios (user_id, actor_email)
  values ((select auth.uid()), actor_email_value)
  returning id into session_id;
  insert into public.logs_atividades (
    user_id, actor_email, actor_name, acao, modulo, descricao, dados_novos
  )
  values (
    (select auth.uid()), actor_email_value, actor_name_value,
    'login', 'autenticacao', 'Login realizado',
    pg_catalog.jsonb_build_object('session_id', session_id)
  );
  return session_id;
end;
$$;

create or replace function public.close_user_session(session_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_email_value text;
  actor_name_value text;
  closed boolean;
begin
  update public.sessoes_usuarios session
  set logout_at = pg_catalog.now()
  where session.id = session_id
    and session.user_id = (select auth.uid())
    and session.logout_at is null
  returning true, session.actor_email into closed, actor_email_value;
  if closed then
    select profile.nome into actor_name_value
    from public.perfis_usuarios profile
    where profile.user_id = (select auth.uid());
    insert into public.logs_atividades (
      user_id, actor_email, actor_name, acao, modulo, descricao,
      dados_novos
    )
    values (
      (select auth.uid()), actor_email_value, actor_name_value,
      'logout', 'autenticacao', 'Sessão encerrada manualmente',
      pg_catalog.jsonb_build_object('session_id', session_id)
    );
  end if;
  return coalesce(closed, false);
end;
$$;

revoke all on function public.begin_user_session()
  from public, anon;
revoke all on function public.close_user_session(uuid)
  from public, anon;
grant execute on function public.begin_user_session() to authenticated;
grant execute on function public.close_user_session(uuid) to authenticated;

create or replace view public.estoque_atual
with (security_invoker = true)
as
select
  movement.loja_id,
  movement.produto_id,
  pg_catalog.sum(movement.quantidade_delta) as quantidade
from public.estoque_movimentacoes movement
group by movement.loja_id, movement.produto_id;

alter table public.perfis_usuarios enable row level security;
alter table public.lojas enable row level security;
alter table public.produtos enable row level security;
alter table public.perdas enable row level security;
alter table public.pedidos enable row level security;
alter table public.tipos_avaria enable row level security;
alter table public.estoque_movimentacoes enable row level security;
alter table public.configuracoes enable row level security;
alter table public.logs_atividades enable row level security;
alter table public.sessoes_usuarios enable row level security;

revoke all on table public.perfis_usuarios, public.lojas, public.produtos,
  public.perdas, public.pedidos, public.tipos_avaria,
  public.estoque_movimentacoes, public.configuracoes,
  public.logs_atividades, public.sessoes_usuarios
  from public, anon;
grant select, update on table public.perfis_usuarios to authenticated;
grant select, update on table public.lojas to authenticated;
grant select, insert, update on table public.produtos to authenticated;
grant select, insert, update on table public.perdas to authenticated;
grant select, insert, update on table public.pedidos to authenticated;
grant select, insert, update on table public.tipos_avaria to authenticated;
grant select, insert on table public.estoque_movimentacoes to authenticated;
grant select, insert, update on table public.configuracoes to authenticated;
grant select on table public.logs_atividades, public.sessoes_usuarios
  to authenticated;
grant select on table public.estoque_atual to authenticated;
grant select, insert, update, delete
  on table public.pendencias_fornecedores to authenticated;

drop policy if exists "Profiles read self or administrators"
  on public.perfis_usuarios;
create policy "Profiles read self or administrators"
  on public.perfis_usuarios for select to authenticated
  using (
    public.is_active_user()
    and (
      user_id = (select auth.uid())
      or public.has_any_role(array['administrador'])
    )
  );
drop policy if exists "Administrators update profiles"
  on public.perfis_usuarios;
create policy "Administrators update profiles"
  on public.perfis_usuarios for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));

drop policy if exists "Active users read stores" on public.lojas;
create policy "Active users read stores"
  on public.lojas for select to authenticated
  using (public.is_active_user() and ativo);
drop policy if exists "Administrators update stores" on public.lojas;
create policy "Administrators update stores"
  on public.lojas for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));

drop policy if exists "Authorized users read products" on public.produtos;
drop policy if exists "Authorized users create products" on public.produtos;
drop policy if exists "Authorized users update products" on public.produtos;
drop policy if exists "Authorized users delete products" on public.produtos;
drop policy if exists "Active users read products" on public.produtos;
drop policy if exists "Managers create products" on public.produtos;
drop policy if exists "Managers update products" on public.produtos;
create policy "Active users read products"
  on public.produtos for select to authenticated
  using (public.is_active_user() and ativo);
create policy "Managers create products"
  on public.produtos for insert to authenticated
  with check (public.has_any_role(array['gerente', 'administrador']));
create policy "Managers update products"
  on public.produtos for update to authenticated
  using (public.has_any_role(array['gerente', 'administrador']))
  with check (public.has_any_role(array['gerente', 'administrador']));

drop policy if exists "Active users read losses" on public.perdas;
drop policy if exists "Managers create losses" on public.perdas;
drop policy if exists "Managers update losses" on public.perdas;
create policy "Active users read losses"
  on public.perdas for select to authenticated
  using (public.is_active_user() and deleted_at is null);
create policy "Managers create losses"
  on public.perdas for insert to authenticated
  with check (public.has_any_role(array['gerente', 'administrador']));
create policy "Managers update losses"
  on public.perdas for update to authenticated
  using (
    public.has_any_role(array['gerente', 'administrador'])
    and deleted_at is null
  )
  with check (public.has_any_role(array['gerente', 'administrador']));

drop policy if exists "Managers read orders" on public.pedidos;
drop policy if exists "Managers create orders" on public.pedidos;
drop policy if exists "Managers update orders" on public.pedidos;
create policy "Managers read orders"
  on public.pedidos for select to authenticated
  using (
    public.has_any_role(array['gerente', 'administrador'])
    and ativo
  );
create policy "Managers create orders"
  on public.pedidos for insert to authenticated
  with check (public.has_any_role(array['gerente', 'administrador']));
create policy "Managers update orders"
  on public.pedidos for update to authenticated
  using (public.has_any_role(array['gerente', 'administrador']))
  with check (public.has_any_role(array['gerente', 'administrador']));

drop policy if exists "Active users read loss types" on public.tipos_avaria;
drop policy if exists "Managers create loss types" on public.tipos_avaria;
drop policy if exists "Managers update loss types" on public.tipos_avaria;
create policy "Active users read loss types"
  on public.tipos_avaria for select to authenticated
  using (public.is_active_user() and ativo);
create policy "Managers create loss types"
  on public.tipos_avaria for insert to authenticated
  with check (public.has_any_role(array['gerente', 'administrador']));
create policy "Managers update loss types"
  on public.tipos_avaria for update to authenticated
  using (public.has_any_role(array['gerente', 'administrador']))
  with check (public.has_any_role(array['gerente', 'administrador']));

drop policy if exists "Active users read stock movements"
  on public.estoque_movimentacoes;
drop policy if exists "Allowed users create stock movements"
  on public.estoque_movimentacoes;
create policy "Active users read stock movements"
  on public.estoque_movimentacoes for select to authenticated
  using (public.is_active_user());
create policy "Allowed users create stock movements"
  on public.estoque_movimentacoes for insert to authenticated
  with check (
    (
      tipo = 'saida'
      and public.has_any_role(array['atendente', 'gerente', 'administrador'])
    )
    or (
      tipo in ('entrada', 'ajuste')
      and public.has_any_role(array['gerente', 'administrador'])
    )
  );

drop policy if exists "Active users read settings" on public.configuracoes;
drop policy if exists "Administrators create settings"
  on public.configuracoes;
drop policy if exists "Administrators update settings"
  on public.configuracoes;
create policy "Active users read settings"
  on public.configuracoes for select to authenticated
  using (public.is_active_user());
create policy "Administrators create settings"
  on public.configuracoes for insert to authenticated
  with check (public.has_any_role(array['administrador']));
create policy "Administrators update settings"
  on public.configuracoes for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));

drop policy if exists "Administrators read activity logs"
  on public.logs_atividades;
drop policy if exists "Administrators read user sessions"
  on public.sessoes_usuarios;
create policy "Administrators read activity logs"
  on public.logs_atividades for select to authenticated
  using (public.has_any_role(array['administrador']));
create policy "Administrators read user sessions"
  on public.sessoes_usuarios for select to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Authenticated users read supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users create supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users update supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users delete supplier debts"
  on public.pendencias_fornecedores;
create policy "Managers read supplier debts"
  on public.pendencias_fornecedores for select to authenticated
  using (public.has_any_role(array['gerente', 'administrador']));
create policy "Managers create supplier debts"
  on public.pendencias_fornecedores for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and public.has_any_role(array['gerente', 'administrador'])
  );
create policy "Managers update supplier debts"
  on public.pendencias_fornecedores for update to authenticated
  using (public.has_any_role(array['gerente', 'administrador']))
  with check (public.has_any_role(array['gerente', 'administrador']));
create policy "Administrators delete supplier debts"
  on public.pendencias_fornecedores for delete to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Users read own authorization"
  on public.usuarios_autorizados;
create policy "Users read own authorization"
  on public.usuarios_autorizados for select to authenticated
  using (user_id = (select auth.uid()));

comment on table public.perdas is
  'Ocorrências de perdas; exclusão lógica somente por administradores.';
comment on table public.logs_atividades is
  'Auditoria imutável, gravada por triggers e RPCs privilegiadas.';
comment on table public.sessoes_usuarios is
  'Sessões com logout registrado somente quando o encerramento é observado.';
