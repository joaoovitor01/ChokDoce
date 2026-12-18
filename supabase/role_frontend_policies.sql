grant insert on table public.lojas to authenticated;

drop policy if exists "Administrators insert stores" on public.lojas;
create policy "Administrators insert stores"
  on public.lojas for insert to authenticated
  with check (public.has_any_role(array['administrador']));

drop policy if exists "Users complete own password change"
  on public.perfis_usuarios;
create policy "Users complete own password change"
  on public.perfis_usuarios for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
