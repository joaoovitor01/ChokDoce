-- Idempotent schema baseline: reuses existing tables and never removes rows.
begin;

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

create table if not exists public.produtos (
  id uuid primary key default gen_random_uuid(),
  code text not null default '',
  name text not null
    check (char_length(btrim(name)) between 1 and 200),
  supplier text not null default '',
  cost numeric(14, 2) not null default 0 check (cost >= 0),
  price numeric(14, 2) not null default 0 check (price >= 0),
  ativo boolean not null default true,
  created_by uuid references auth.users (id) on delete set null,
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

create table if not exists public.perdas (
  id uuid primary key default gen_random_uuid(),
  data_ocorrencia date not null default current_date,
  loja_id uuid not null references public.lojas (id) on delete restrict,
  pedido_id uuid references public.pedidos (id) on delete set null,
  produto_id uuid references public.produtos (id) on delete set null,
  produto_nome text not null,
  codigo text not null default '',
  fornecedor text not null default '',
  responsavel_nome text not null default '',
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
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.pendencias_fornecedores (
  id uuid primary key default gen_random_uuid(),
  fornecedor text not null
    check (char_length(btrim(fornecedor)) between 1 and 120),
  valor_devido numeric(14, 2) not null check (valor_devido > 0),
  descricao text not null
    check (char_length(btrim(descricao)) between 1 and 500),
  status text not null default 'aberto'
    check (status in ('aberto', 'quitado')),
  user_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  legacy_id text unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.usuarios_autorizados (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.configuracoes (
  chave text primary key,
  valor jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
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
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.sessoes_usuarios (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete set null,
  actor_email text not null,
  login_at timestamptz not null default now(),
  logout_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.perfis_usuarios
  add column if not exists updated_at timestamptz not null default now();
alter table public.lojas
  add column if not exists updated_at timestamptz not null default now();
alter table public.produtos
  add column if not exists ativo boolean not null default true,
  add column if not exists created_by uuid references auth.users (id) on delete set null,
  add column if not exists updated_at timestamptz not null default now();
alter table public.pedidos
  add column if not exists updated_at timestamptz not null default now();
alter table public.perdas
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists responsavel_nome text not null default '';
alter table public.tipos_avaria
  add column if not exists updated_at timestamptz not null default now();
alter table public.estoque_movimentacoes
  add column if not exists updated_at timestamptz not null default now();
alter table public.pendencias_fornecedores
  add column if not exists updated_at timestamptz not null default now();
alter table public.usuarios_autorizados
  add column if not exists updated_at timestamptz not null default now();
alter table public.configuracoes
  add column if not exists created_at timestamptz not null default now();
alter table public.logs_atividades
  add column if not exists updated_at timestamptz not null default now();
alter table public.sessoes_usuarios
  add column if not exists updated_at timestamptz not null default now();

create unique index if not exists produtos_code_unique_idx
  on public.produtos (code)
  where code <> '';
create unique index if not exists produtos_name_unique_idx
  on public.produtos (lower(btrim(name)));
create index if not exists produtos_name_idx
  on public.produtos (name);
create index if not exists perfis_usuarios_role_active_idx
  on public.perfis_usuarios (role, ativo);
create index if not exists perdas_loja_created_idx
  on public.perdas (loja_id, created_at desc)
  where deleted_at is null;
create index if not exists perdas_product_created_idx
  on public.perdas (produto_id, created_at desc)
  where deleted_at is null;
create index if not exists pedidos_store_date_idx
  on public.pedidos (loja_id, data desc);
create index if not exists estoque_movimentacoes_loja_product_idx
  on public.estoque_movimentacoes (loja_id, produto_id, created_at desc);
create index if not exists pendencias_fornecedores_user_status_created_idx
  on public.pendencias_fornecedores (user_id, status, created_at desc);
create index if not exists logs_atividades_created_idx
  on public.logs_atividades (created_at desc);
create index if not exists logs_atividades_user_created_idx
  on public.logs_atividades (user_id, created_at desc);
create index if not exists sessoes_usuarios_user_login_idx
  on public.sessoes_usuarios (user_id, login_at desc);

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.created_at := old.created_at;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.touch_updated_at()
  from public, anon, authenticated;

drop trigger if exists touch_updated_at on public.perfis_usuarios;
drop trigger if exists touch_updated_at on public.lojas;
create trigger touch_updated_at
  before update on public.lojas
  for each row execute function public.touch_updated_at();
drop trigger if exists touch_updated_at on public.produtos;
drop trigger if exists produtos_set_timestamps on public.produtos;
drop trigger if exists touch_updated_at on public.pedidos;
drop trigger if exists touch_updated_at on public.perdas;
drop trigger if exists touch_updated_at on public.tipos_avaria;
create trigger touch_updated_at
  before update on public.tipos_avaria
  for each row execute function public.touch_updated_at();
drop trigger if exists touch_updated_at on public.estoque_movimentacoes;
drop trigger if exists touch_updated_at on public.pendencias_fornecedores;
drop trigger if exists touch_updated_at on public.usuarios_autorizados;
create trigger touch_updated_at
  before update on public.usuarios_autorizados
  for each row execute function public.touch_updated_at();
drop trigger if exists touch_updated_at on public.configuracoes;
create trigger touch_updated_at
  before update on public.configuracoes
  for each row execute function public.touch_updated_at();
drop trigger if exists touch_updated_at on public.sessoes_usuarios;
create trigger touch_updated_at
  before update on public.sessoes_usuarios
  for each row execute function public.touch_updated_at();

insert into public.lojas (nome, codigo)
values
  ('Loja 01', 'loja_01'),
  ('Loja 02', 'loja_02'),
  ('Loja 03', 'loja_03'),
  ('Loja 04', 'loja_04'),
  ('Loja 05', 'loja_05'),
  ('Centro de Distribuição (CD)', 'cd')
on conflict (codigo) do nothing;

create or replace view public.estoque_atual
with (security_invoker = true)
as
select
  movimento.loja_id,
  movimento.produto_id,
  pg_catalog.sum(movimento.quantidade_delta) as quantidade
from public.estoque_movimentacoes movimento
group by movimento.loja_id, movimento.produto_id;

alter table public.perfis_usuarios enable row level security;
alter table public.lojas enable row level security;
alter table public.produtos enable row level security;
alter table public.pedidos enable row level security;
alter table public.perdas enable row level security;
alter table public.tipos_avaria enable row level security;
alter table public.estoque_movimentacoes enable row level security;
alter table public.pendencias_fornecedores enable row level security;
alter table public.usuarios_autorizados enable row level security;
alter table public.configuracoes enable row level security;
alter table public.logs_atividades enable row level security;
alter table public.sessoes_usuarios enable row level security;

commit;
