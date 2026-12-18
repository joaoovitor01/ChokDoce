-- Replaces authorization policies and installs audit/session safeguards.
begin;

create or replace function public.current_user_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select perfil.role
  from public.perfis_usuarios perfil
  where perfil.user_id = (select auth.uid())
    and perfil.ativo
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
    coalesce(
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      split_part(coalesce(new.email, ''), '@', 1)
    ),
    coalesce(lower(new.email), ''),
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
  for each row execute function public.create_inactive_user_profile();

create or replace function public.profiles_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if new.user_id is distinct from old.user_id then
      raise exception 'O vínculo do perfil com a conta Auth é imutável';
    end if;
    if old.user_id = (select auth.uid())
      and (
        new.nome is distinct from old.nome
        or new.email is distinct from old.email
        or new.role is distinct from old.role
        or new.ativo is distinct from old.ativo
      ) then
      raise exception 'Você só pode concluir a troca da sua própria senha';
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
  for each row execute function public.profiles_set_metadata();

create or replace function public.products_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if not new.ativo
      and public.current_user_role() is distinct from 'administrador' then
      raise exception 'Somente administradores podem arquivar produtos';
    end if;
    new.created_by := (select auth.uid());
    new.created_at := pg_catalog.now();
  else
    new.created_by := old.created_by;
    new.created_at := old.created_at;
    if old.ativo is distinct from new.ativo
      and public.current_user_role() is distinct from 'administrador' then
      raise exception 'Somente administradores podem arquivar ou reativar produtos';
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
  for each row execute function public.products_set_metadata();

create or replace function public.losses_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.deleted_at is not null
      and public.current_user_role() is distinct from 'administrador' then
      raise exception 'Somente administradores podem arquivar ocorrências';
    end if;
    if new.deleted_at is not null
      and char_length(btrim(coalesce(new.delete_reason, ''))) < 5 then
      raise exception 'Informe uma justificativa de pelo menos 5 caracteres';
    end if;
    new.responsavel_id := (select auth.uid());
    new.created_at := pg_catalog.now();
    select coalesce(perfil.nome, '')
      into new.responsavel_nome
      from public.perfis_usuarios perfil
      where perfil.user_id = (select auth.uid());
    new.responsavel_nome := coalesce(new.responsavel_nome, '');
  else
    new.responsavel_id := old.responsavel_id;
    new.responsavel_nome := old.responsavel_nome;
    new.created_at := old.created_at;
    if old.deleted_at is null and new.deleted_at is not null then
      if public.current_user_role() is distinct from 'administrador' then
        raise exception 'Somente administradores podem arquivar ocorrências';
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

revoke all on function public.losses_set_metadata()
  from public, anon, authenticated;
drop trigger if exists perdas_set_metadata on public.perdas;
create trigger perdas_set_metadata
  before insert or update on public.perdas
  for each row execute function public.losses_set_metadata();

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
    if old.ativo is distinct from new.ativo
      and public.current_user_role() is distinct from 'administrador' then
      raise exception 'Somente administradores podem arquivar ou reativar pedidos';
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
  for each row execute function public.orders_set_metadata();

create or replace function public.stock_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_balance numeric;
  old_balance numeric;
  old_lock_key bigint;
  new_lock_key bigint;
begin
  if tg_op = 'DELETE' then
    old_lock_key := pg_catalog.hashtextextended(
      old.loja_id::text || ':' || old.produto_id::text,
      0
    );
    perform pg_catalog.pg_advisory_xact_lock(old_lock_key);
    select coalesce(pg_catalog.sum(movimento.quantidade_delta), 0)
      into current_balance
      from public.estoque_movimentacoes movimento
      where movimento.loja_id = old.loja_id
        and movimento.produto_id = old.produto_id
        and movimento.id <> old.id;
    if current_balance < 0 then
      raise exception 'A exclusão deixaria o estoque negativo';
    end if;
    return old;
  elsif tg_op = 'UPDATE' then
    new.responsavel_id := old.responsavel_id;
    new.created_at := old.created_at;
    old_lock_key := pg_catalog.hashtextextended(
      old.loja_id::text || ':' || old.produto_id::text,
      0
    );
    new_lock_key := pg_catalog.hashtextextended(
      new.loja_id::text || ':' || new.produto_id::text,
      0
    );
    if old_lock_key = new_lock_key then
      perform pg_catalog.pg_advisory_xact_lock(old_lock_key);
    elsif old_lock_key < new_lock_key then
      perform pg_catalog.pg_advisory_xact_lock(old_lock_key);
      perform pg_catalog.pg_advisory_xact_lock(new_lock_key);
    else
      perform pg_catalog.pg_advisory_xact_lock(new_lock_key);
      perform pg_catalog.pg_advisory_xact_lock(old_lock_key);
    end if;
  else
    new.responsavel_id := (select auth.uid());
    new.created_at := pg_catalog.now();
    new_lock_key := pg_catalog.hashtextextended(
      new.loja_id::text || ':' || new.produto_id::text,
      0
    );
    perform pg_catalog.pg_advisory_xact_lock(new_lock_key);
  end if;
  if new.tipo = 'entrada' and new.quantidade_delta <= 0 then
    raise exception 'Entradas precisam ter quantidade positiva';
  end if;
  if new.tipo = 'saida' and new.quantidade_delta >= 0 then
    raise exception 'Saídas precisam ter quantidade negativa';
  end if;
  if new.tipo = 'ajuste'
    and public.current_user_role() is distinct from 'administrador' then
    raise exception 'Ajustes exigem perfil de administrador';
  end if;
  if tg_op = 'INSERT' then
    select coalesce(pg_catalog.sum(movimento.quantidade_delta), 0)
      into current_balance
      from public.estoque_movimentacoes movimento
      where movimento.loja_id = new.loja_id
        and movimento.produto_id = new.produto_id;
  else
    select coalesce(pg_catalog.sum(movimento.quantidade_delta), 0)
      into current_balance
      from public.estoque_movimentacoes movimento
      where movimento.loja_id = new.loja_id
        and movimento.produto_id = new.produto_id
        and movimento.id <> old.id;
    if row(new.loja_id, new.produto_id)
      is distinct from row(old.loja_id, old.produto_id) then
      select coalesce(pg_catalog.sum(movimento.quantidade_delta), 0)
        into old_balance
        from public.estoque_movimentacoes movimento
        where movimento.loja_id = old.loja_id
          and movimento.produto_id = old.produto_id
          and movimento.id <> old.id;
      if old_balance < 0 then
        raise exception 'A alteração deixaria o estoque anterior negativo';
      end if;
    end if;
  end if;
  if current_balance + new.quantidade_delta < 0 then
    raise exception 'A movimentação deixaria o estoque negativo';
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.stock_set_metadata()
  from public, anon, authenticated;
drop trigger if exists estoque_set_metadata on public.estoque_movimentacoes;
create trigger estoque_set_metadata
  before insert or update or delete on public.estoque_movimentacoes
  for each row execute function public.stock_set_metadata();

create or replace function public.config_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  else
    new.created_at := pg_catalog.now();
  end if;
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
  for each row execute function public.config_set_metadata();

create or replace function public.supplier_debts_set_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.user_id := (select auth.uid());
    new.created_at := pg_catalog.now();
  else
    new.user_id := old.user_id;
    new.created_at := old.created_at;
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

revoke all on function public.supplier_debts_set_metadata()
  from public, anon, authenticated;
drop trigger if exists pendencias_fornecedores_set_metadata
  on public.pendencias_fornecedores;
create trigger pendencias_fornecedores_set_metadata
  before insert or update on public.pendencias_fornecedores
  for each row execute function public.supplier_debts_set_metadata();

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
  if tg_op <> 'INSERT' then
    old_data := to_jsonb(old);
  end if;
  if tg_op <> 'DELETE' then
    new_data := to_jsonb(new);
  end if;
  actor_id := (select auth.uid());
  action_name := lower(tg_op);
  if tg_table_name = 'perdas'
    and old_data ->> 'deleted_at' is null
    and new_data ->> 'deleted_at' is not null then
    action_name := 'arquivamento';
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
    when 'usuarios_autorizados' then 'usuarios'
    when 'configuracoes' then 'configuracoes'
    else tg_table_name
  end;
  select perfil.email, perfil.nome
    into actor_email_value, actor_name_value
    from public.perfis_usuarios perfil
    where perfil.user_id = actor_id;
  if actor_id is null then
    actor_name_value := 'Sistema';
  end if;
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
  after insert or update or delete on public.perdas
  for each row execute function public.write_activity_audit();
drop trigger if exists produtos_activity_audit on public.produtos;
create trigger produtos_activity_audit
  after insert or update or delete on public.produtos
  for each row execute function public.write_activity_audit();
drop trigger if exists pedidos_activity_audit on public.pedidos;
create trigger pedidos_activity_audit
  after insert or update or delete on public.pedidos
  for each row execute function public.write_activity_audit();
drop trigger if exists estoque_activity_audit on public.estoque_movimentacoes;
create trigger estoque_activity_audit
  after insert or update or delete on public.estoque_movimentacoes
  for each row execute function public.write_activity_audit();
drop trigger if exists fornecedores_activity_audit
  on public.pendencias_fornecedores;
create trigger fornecedores_activity_audit
  after insert or update or delete on public.pendencias_fornecedores
  for each row execute function public.write_activity_audit();
drop trigger if exists profiles_activity_audit on public.perfis_usuarios;
create trigger profiles_activity_audit
  after insert or update or delete on public.perfis_usuarios
  for each row execute function public.write_activity_audit();
drop trigger if exists authorized_users_activity_audit
  on public.usuarios_autorizados;
create trigger authorized_users_activity_audit
  after insert or update or delete on public.usuarios_autorizados
  for each row execute function public.write_activity_audit();
drop trigger if exists lojas_activity_audit on public.lojas;
create trigger lojas_activity_audit
  after insert or update or delete on public.lojas
  for each row execute function public.write_activity_audit();
drop trigger if exists loss_types_activity_audit on public.tipos_avaria;
create trigger loss_types_activity_audit
  after insert or update or delete on public.tipos_avaria
  for each row execute function public.write_activity_audit();
drop trigger if exists settings_activity_audit on public.configuracoes;
create trigger settings_activity_audit
  after insert or update or delete on public.configuracoes
  for each row execute function public.write_activity_audit();

create or replace function public.begin_user_session()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_session_id uuid;
  actor_email_value text;
  actor_name_value text;
begin
  if not public.is_active_user() then
    raise exception 'Usuário inativo ou sem perfil autorizado';
  end if;
  select perfil.email, perfil.nome
    into actor_email_value, actor_name_value
    from public.perfis_usuarios perfil
    where perfil.user_id = (select auth.uid());
  insert into public.sessoes_usuarios (user_id, actor_email)
  values ((select auth.uid()), actor_email_value)
  returning id into new_session_id;
  insert into public.logs_atividades (
    user_id, actor_email, actor_name, acao, modulo, descricao, dados_novos
  )
  values (
    (select auth.uid()), actor_email_value, actor_name_value,
    'login', 'autenticacao', 'Login realizado',
    pg_catalog.jsonb_build_object('session_id', new_session_id)
  );
  return new_session_id;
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
  update public.sessoes_usuarios sessao
  set logout_at = pg_catalog.now(),
      updated_at = pg_catalog.now()
  where sessao.id = $1
    and sessao.user_id = (select auth.uid())
    and sessao.logout_at is null
  returning sessao.actor_email into actor_email_value;
  closed := found;
  if closed then
    select perfil.nome
      into actor_name_value
      from public.perfis_usuarios perfil
      where perfil.user_id = (select auth.uid());
    insert into public.logs_atividades (
      user_id, actor_email, actor_name, acao, modulo, descricao,
      dados_novos
    )
    values (
      (select auth.uid()), actor_email_value, actor_name_value,
      'logout', 'autenticacao', 'Sessão encerrada manualmente',
      pg_catalog.jsonb_build_object('session_id', $1)
    );
  end if;
  return coalesce(closed, false);
end;
$$;

revoke all on function public.begin_user_session() from public, anon;
revoke all on function public.close_user_session(uuid) from public, anon;
grant execute on function public.begin_user_session() to authenticated;
grant execute on function public.close_user_session(uuid) to authenticated;

revoke all on table public.perfis_usuarios, public.lojas, public.produtos,
  public.pedidos, public.perdas, public.tipos_avaria,
  public.estoque_movimentacoes, public.pendencias_fornecedores,
  public.usuarios_autorizados, public.configuracoes,
  public.logs_atividades, public.sessoes_usuarios
  from public, anon, authenticated;

grant select, update, delete on public.perfis_usuarios to authenticated;
grant select, insert, update, delete on public.lojas to authenticated;
grant select, insert, update, delete on public.produtos to authenticated;
grant select, insert, update, delete on public.pedidos to authenticated;
grant select, insert, update, delete on public.perdas to authenticated;
grant select, insert, update, delete on public.tipos_avaria to authenticated;
grant select, insert, update, delete
  on public.estoque_movimentacoes to authenticated;
grant select, insert, update, delete
  on public.pendencias_fornecedores to authenticated;
grant select, insert, update, delete
  on public.usuarios_autorizados to authenticated;
grant select, insert, update, delete on public.configuracoes to authenticated;
grant select on public.logs_atividades, public.sessoes_usuarios
  to authenticated;
revoke all on table public.estoque_atual
  from public, anon, authenticated;
grant select on public.estoque_atual to authenticated;

drop policy if exists "Profiles read self or administrators"
  on public.perfis_usuarios;
drop policy if exists "Administrators update profiles"
  on public.perfis_usuarios;
drop policy if exists "Users complete own password change"
  on public.perfis_usuarios;
drop policy if exists "Administrators delete profiles"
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
create policy "Administrators update profiles"
  on public.perfis_usuarios for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));
create policy "Users complete own password change"
  on public.perfis_usuarios for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
drop policy if exists "Active users read stores" on public.lojas;
drop policy if exists "Administrators insert stores" on public.lojas;
drop policy if exists "Administrators update stores" on public.lojas;
drop policy if exists "Administrators delete stores" on public.lojas;
create policy "Active users read stores"
  on public.lojas for select to authenticated
  using (
    (public.is_active_user() and ativo)
    or public.has_any_role(array['administrador'])
  );
create policy "Administrators insert stores"
  on public.lojas for insert to authenticated
  with check (public.has_any_role(array['administrador']));
create policy "Administrators update stores"
  on public.lojas for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));
create policy "Administrators delete stores"
  on public.lojas for delete to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Authorized users read products" on public.produtos;
drop policy if exists "Authorized users create products" on public.produtos;
drop policy if exists "Authorized users update products" on public.produtos;
drop policy if exists "Authorized users delete products" on public.produtos;
drop policy if exists "Active users read products" on public.produtos;
drop policy if exists "Managers create products" on public.produtos;
drop policy if exists "Managers update products" on public.produtos;
drop policy if exists "Administrators delete products" on public.produtos;
create policy "Active users read products"
  on public.produtos for select to authenticated
  using (
    (public.is_active_user() and ativo)
    or public.has_any_role(array['administrador'])
  );
create policy "Managers create products"
  on public.produtos for insert to authenticated
  with check (public.has_any_role(array['gerente', 'administrador']));
create policy "Managers update products"
  on public.produtos for update to authenticated
  using (public.has_any_role(array['gerente', 'administrador']))
  with check (public.has_any_role(array['gerente', 'administrador']));
create policy "Administrators delete products"
  on public.produtos for delete to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Active users read losses" on public.perdas;
drop policy if exists "Managers create losses" on public.perdas;
drop policy if exists "Managers update losses" on public.perdas;
drop policy if exists "Administrators delete losses" on public.perdas;
create policy "Active users read losses"
  on public.perdas for select to authenticated
  using (
    (public.is_active_user() and deleted_at is null)
    or public.has_any_role(array['administrador'])
  );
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
drop policy if exists "Active users read orders" on public.pedidos;
drop policy if exists "Managers create orders" on public.pedidos;
drop policy if exists "Managers update orders" on public.pedidos;
drop policy if exists "Administrators read orders" on public.pedidos;
drop policy if exists "Administrators create orders" on public.pedidos;
drop policy if exists "Administrators update orders" on public.pedidos;
drop policy if exists "Administrators delete orders" on public.pedidos;
create policy "Active users read orders"
  on public.pedidos for select to authenticated
  using (
    (public.is_active_user() and ativo)
    or public.has_any_role(array['administrador'])
  );
create policy "Administrators create orders"
  on public.pedidos for insert to authenticated
  with check (public.has_any_role(array['administrador']));
create policy "Administrators update orders"
  on public.pedidos for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));
create policy "Administrators delete orders"
  on public.pedidos for delete to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Active users read loss types" on public.tipos_avaria;
drop policy if exists "Managers create loss types" on public.tipos_avaria;
drop policy if exists "Managers update loss types" on public.tipos_avaria;
drop policy if exists "Administrators create loss types" on public.tipos_avaria;
drop policy if exists "Administrators update loss types" on public.tipos_avaria;
drop policy if exists "Administrators delete loss types" on public.tipos_avaria;
create policy "Active users read loss types"
  on public.tipos_avaria for select to authenticated
  using (
    (public.is_active_user() and ativo)
    or public.has_any_role(array['administrador'])
  );
create policy "Administrators create loss types"
  on public.tipos_avaria for insert to authenticated
  with check (public.has_any_role(array['administrador']));
create policy "Administrators update loss types"
  on public.tipos_avaria for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));
create policy "Administrators delete loss types"
  on public.tipos_avaria for delete to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Active users read stock movements"
  on public.estoque_movimentacoes;
drop policy if exists "Authorized users create stock movements"
  on public.estoque_movimentacoes;
drop policy if exists "Allowed users create stock movements"
  on public.estoque_movimentacoes;
drop policy if exists "Administrators update stock movements"
  on public.estoque_movimentacoes;
drop policy if exists "Administrators delete stock movements"
  on public.estoque_movimentacoes;
create policy "Active users read stock movements"
  on public.estoque_movimentacoes for select to authenticated
  using (public.is_active_user());
create policy "Authorized users create stock movements"
  on public.estoque_movimentacoes for insert to authenticated
  with check (
    (
      tipo = 'saida'
      and public.has_any_role(array['atendente', 'gerente', 'administrador'])
    )
    or (
      tipo = 'entrada'
      and public.has_any_role(array['administrador'])
    )
    or (
      tipo = 'ajuste'
      and public.has_any_role(array['administrador'])
    )
  );
create policy "Administrators update stock movements"
  on public.estoque_movimentacoes for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));
create policy "Administrators delete stock movements"
  on public.estoque_movimentacoes for delete to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Managers read supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Active users read supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Managers create supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Managers update supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Administrators read supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Administrators create supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Administrators update supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Administrators delete supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users read supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users create supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users update supplier debts"
  on public.pendencias_fornecedores;
drop policy if exists "Authenticated users delete supplier debts"
  on public.pendencias_fornecedores;
create policy "Active users read supplier debts"
  on public.pendencias_fornecedores for select to authenticated
  using (public.is_active_user());
create policy "Administrators create supplier debts"
  on public.pendencias_fornecedores for insert to authenticated
  with check (public.has_any_role(array['administrador']));
create policy "Administrators update supplier debts"
  on public.pendencias_fornecedores for update to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));
create policy "Administrators delete supplier debts"
  on public.pendencias_fornecedores for delete to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Active users read settings" on public.configuracoes;
drop policy if exists "Administrators create settings"
  on public.configuracoes;
drop policy if exists "Administrators update settings"
  on public.configuracoes;
drop policy if exists "Administrators delete settings"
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
create policy "Administrators delete settings"
  on public.configuracoes for delete to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Administrators read activity logs"
  on public.logs_atividades;
create policy "Administrators read activity logs"
  on public.logs_atividades for select to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Administrators read user sessions"
  on public.sessoes_usuarios;
create policy "Administrators read user sessions"
  on public.sessoes_usuarios for select to authenticated
  using (public.has_any_role(array['administrador']));

drop policy if exists "Users read own authorization"
  on public.usuarios_autorizados;
drop policy if exists "Users read own authorization or administrators"
  on public.usuarios_autorizados;
drop policy if exists "Administrators manage legacy authorization"
  on public.usuarios_autorizados;
create policy "Users read own authorization or administrators"
  on public.usuarios_autorizados for select to authenticated
  using (
    user_id = (select auth.uid())
    or public.has_any_role(array['administrador'])
  );
create policy "Administrators manage legacy authorization"
  on public.usuarios_autorizados for all to authenticated
  using (public.has_any_role(array['administrador']))
  with check (public.has_any_role(array['administrador']));

comment on table public.usuarios_autorizados is
  'Compatibilidade legada. perfis_usuarios é a fonte atual de papel e status.';
comment on table public.perdas is
  'Ocorrências por unidade; arquivamento lógico restrito a administradores.';
comment on table public.logs_atividades is
  'Auditoria imutável, gravada por triggers e funções privilegiadas.';
comment on table public.sessoes_usuarios is
  'Histórico de sessões; encerramento registrado quando observado pelo cliente.';

commit;
