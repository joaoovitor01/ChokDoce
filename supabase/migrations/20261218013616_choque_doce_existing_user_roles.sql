-- Aligns profiles for existing Auth accounts; does not create Auth users.
begin;

do $$
declare
  missing_emails text;
begin
  select pg_catalog.string_agg(required.email, ', ')
    into missing_emails
    from (
      values
        ('atendente@gmail.com'),
        ('gerente@gmail.com'),
        ('joaojoaovitor093@gmail.com'),
        ('andressaferreira@gmail.com'),
        ('joaollopes71@gmail.com')
    ) as required(email)
    where not exists (
      select 1
      from auth.users usuario
      where pg_catalog.lower(usuario.email) = required.email
    );
  if missing_emails is not null then
    raise exception
      'Contas Auth esperadas não encontradas; nenhum perfil foi alterado: %',
      missing_emails;
  end if;
end;
$$;

with expected(email, role) as (
  values
    ('atendente@gmail.com', 'atendente'),
    ('gerente@gmail.com', 'gerente'),
    ('joaojoaovitor093@gmail.com', 'administrador'),
    ('andressaferreira@gmail.com', 'administrador'),
    ('joaollopes71@gmail.com', 'administrador')
)
insert into public.perfis_usuarios as perfil (
  user_id,
  nome,
  email,
  role
)
select
  usuario.id,
  coalesce(
    nullif(pg_catalog.btrim(usuario.raw_user_meta_data ->> 'full_name'), ''),
    pg_catalog.split_part(usuario.email, '@', 1)
  ),
  pg_catalog.lower(usuario.email),
  expected.role
from auth.users usuario
join expected
  on pg_catalog.lower(usuario.email) = expected.email
on conflict (user_id) do update
set email = excluded.email,
    role = excluded.role
where (perfil.email, perfil.role)
  is distinct from (excluded.email, excluded.role);

do $$
declare
  incorrect_emails text;
begin
  with expected(email, role) as (
    values
      ('atendente@gmail.com', 'atendente'),
      ('gerente@gmail.com', 'gerente'),
      ('joaojoaovitor093@gmail.com', 'administrador'),
      ('andressaferreira@gmail.com', 'administrador'),
      ('joaollopes71@gmail.com', 'administrador')
  )
  select pg_catalog.string_agg(expected.email, ', ')
    into incorrect_emails
    from expected
    join auth.users usuario
      on pg_catalog.lower(usuario.email) = expected.email
    left join public.perfis_usuarios perfil
      on perfil.user_id = usuario.id
    where perfil.user_id is null
      or perfil.role is distinct from expected.role
      or pg_catalog.lower(perfil.email) is distinct from expected.email;
  if incorrect_emails is not null then
    raise exception
      'Validação dos perfis falhou para: %',
      incorrect_emails;
  end if;
end;
$$;

commit;
