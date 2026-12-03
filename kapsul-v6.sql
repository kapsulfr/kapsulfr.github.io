-- Kapsul v6 : comptes avec pseudo et anti-pause
-- À coller dans Supabase : SQL Editor → New query → Run (après kapsul-v5.sql)

-- 1. Un compte créé avec un pseudo ne peut jamais devenir professeur
create or replace function public.est_prof() returns boolean
language sql stable security definer set search_path = ''
as '
  select exists (
    select 1 from auth.users u
    where u.id = auth.uid()
      and u.email_confirmed_at is not null
      and lower(u.email) not like ''frkapsul+%@gmail.com''
      and (lower(u.email) = ''achatlothaire@gmail.com''
           or exists (select 1 from public.profs_autorises p where p.email = lower(u.email)))
  )';
revoke all on function public.est_prof() from public, anon;
grant execute on function public.est_prof() to authenticated;

-- 2. Petite fonction appelée régulièrement pour que le projet reste actif
create or replace function public.kapsul_ping() returns integer
language sql stable security definer set search_path = ''
as 'select count(*)::integer from public.classes_prof';
revoke all on function public.kapsul_ping() from public;
grant execute on function public.kapsul_ping() to anon, authenticated;
