-- Kapsul v5 : seuls les professeurs validés par l'administrateur peuvent créer des classes
-- À coller dans Supabase : SQL Editor → New query → Run (après kapsul-v4.sql)

-- 1. La liste des professeurs autorisés (seul l'administrateur peut la modifier)
create table if not exists public.profs_autorises (
  email text primary key check (email = lower(email) and char_length(email) between 3 and 120),
  nom text not null default '' check (char_length(nom) <= 60),
  created_at timestamptz not null default now()
);
alter table public.profs_autorises enable row level security;
drop policy if exists "admin ou soi lit" on public.profs_autorises;
drop policy if exists "admin ajoute" on public.profs_autorises;
drop policy if exists "admin retire" on public.profs_autorises;
create policy "admin ou soi lit" on public.profs_autorises for select to authenticated
  using (lower(coalesce(auth.jwt() ->> 'email', '')) in (email, 'achatlothaire@gmail.com'));
create policy "admin ajoute" on public.profs_autorises for insert to authenticated
  with check (lower(coalesce(auth.jwt() ->> 'email', '')) = 'achatlothaire@gmail.com');
create policy "admin retire" on public.profs_autorises for delete to authenticated
  using (lower(coalesce(auth.jwt() ->> 'email', '')) = 'achatlothaire@gmail.com');
revoke all on public.profs_autorises from anon;
grant select, insert, delete on public.profs_autorises to authenticated;

-- 2. Est-ce que la personne connectée est un professeur validé (ou l'administrateur) ?
--    L'adresse email du compte doit avoir été confirmée.
create or replace function public.est_prof() returns boolean
language sql stable security definer set search_path = ''
as '
  select exists (
    select 1 from auth.users u
    where u.id = auth.uid()
      and u.email_confirmed_at is not null
      and (lower(u.email) = ''achatlothaire@gmail.com''
           or exists (select 1 from public.profs_autorises p where p.email = lower(u.email)))
  )';
revoke all on function public.est_prof() from public, anon;
grant execute on function public.est_prof() to authenticated;

-- 3. Créer, modifier une classe et donner des devoirs : réservé aux professeurs validés
drop policy if exists "prof cree" on public.classes_prof;
create policy "prof cree" on public.classes_prof for insert to authenticated
  with check ((select auth.uid()) = prof and public.est_prof());
drop policy if exists "prof modifie" on public.classes_prof;
create policy "prof modifie" on public.classes_prof for update to authenticated
  using ((select auth.uid()) = prof and public.est_prof())
  with check ((select auth.uid()) = prof and public.est_prof());
drop policy if exists "prof ajoute devoir" on public.devoirs_prof;
create policy "prof ajoute devoir" on public.devoirs_prof for insert to authenticated
  with check ((select auth.uid()) = prof and public.est_prof()
    and exists (select 1 from public.classes_prof c where c.code = devoirs_prof.code and c.prof = (select auth.uid())));
