-- Kapsul v9 : fusion des collèges, suppression d'une classe, mode maintenance
-- À lancer une seule fois dans Supabase → SQL Editor, APRÈS kapsul-v8.sql. Peut être relancé sans danger.

-- 1. Harmoniser le nom d'un collège (toutes les variantes deviennent un seul nom)
create or replace function public.admin_fusion_college(variantes text[], nouveau text) returns integer
language plpgsql security definer set search_path = ''
as $$
declare n integer;
begin
  if not public.est_admin() then raise exception 'interdit'; end if;
  if nouveau is null or char_length(trim(nouveau)) not between 1 and 60 then raise exception 'nom invalide'; end if;
  update public.joueurs set college = trim(nouveau) where college = any(variantes) and college <> trim(nouveau);
  get diagnostics n = row_count;
  update public.classes_prof set college = trim(nouveau) where college = any(variantes) and college <> trim(nouveau);
  insert into public.admin_journal(action, cible, detail)
    values ('fusion de collèges', left(trim(nouveau), 120), left(array_to_string(variantes, ' / '), 300));
  return n;
end $$;
revoke all on function public.admin_fusion_college(text[], text) from public, anon;
grant execute on function public.admin_fusion_college(text[], text) to authenticated;

-- 2. Supprimer une classe de prof (ses devoirs partent avec ; les élèves restent inscrits)
create or replace function public.admin_supprimer_classe(c text) returns void
language plpgsql security definer set search_path = ''
as $$
declare nm text;
begin
  if not public.est_admin() then raise exception 'interdit'; end if;
  select nom into nm from public.classes_prof where code = c;
  if nm is null then raise exception 'classe introuvable'; end if;
  update public.joueurs set code_classe = '' where code_classe = c;
  delete from public.classes_prof where code = c;
  insert into public.admin_journal(action, cible, detail) values ('suppression de classe', nm || ' (' || c || ')', '');
end $$;
revoke all on function public.admin_supprimer_classe(text) from public, anon;
grant execute on function public.admin_supprimer_classe(text) to authenticated;

-- 3. Réglages du site lus par tout le monde (mode maintenance)
create table if not exists public.reglages_site (
  cle text primary key check (char_length(cle) between 1 and 40),
  valeur jsonb not null default '{}'::jsonb check (pg_column_size(valeur) <= 4000),
  updated_at timestamptz not null default now()
);
alter table public.reglages_site enable row level security;
drop policy if exists "reglages lisibles" on public.reglages_site;
drop policy if exists "admin ecrit les reglages" on public.reglages_site;
create policy "reglages lisibles" on public.reglages_site for select to anon, authenticated using (true);
create policy "admin ecrit les reglages" on public.reglages_site for all to authenticated using (public.est_admin()) with check (public.est_admin());
grant select on public.reglages_site to anon;
grant select, insert, update, delete on public.reglages_site to authenticated;
insert into public.reglages_site(cle, valeur) values ('maintenance', '{"actif":false,"message":"","zones":[]}') on conflict (cle) do nothing;
