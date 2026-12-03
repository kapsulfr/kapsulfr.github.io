-- Kapsul v7 : évaluation diagnostique et relance des élèves
-- À coller dans Supabase : SQL Editor → New query → Run (après kapsul-v6.sql)

-- 1. Nouveau type de devoir : l'évaluation diagnostique
alter table public.devoirs_prof drop constraint if exists devoirs_prof_type_check;
alter table public.devoirs_prof add constraint devoirs_prof_type_check
  check (type in ('cours','quiz','exos','test','diag'));

-- 2. Le détail des réponses (1 = réussie, 0 = ratée), pour voir ce que la classe sait déjà
alter table public.devoirs_faits add column if not exists detail text
  check (detail is null or detail ~ '^[01]{1,30}$');

-- 3. Un professeur validé peut relancer toute sa classe (200 messages par jour au lieu de 20)
create or replace function public.kapsul_limite_enc() returns trigger
language plpgsql security definer set search_path = ''
as '
declare lim integer := 20;
begin
  if public.est_prof() then lim := 200; end if;
  if (select count(*) from public.encouragements where de = new.de and created_at > now() - interval ''1 day'') >= lim then
    raise exception ''limite de % encouragements par jour'', lim;
  end if;
  return new;
end';
