-- Kapsul v21 · parrainage et tournoi des collèges
-- À coller dans Supabase : SQL Editor → New query → Run (une seule fois)

-- 1. Parrainage : qui a invité qui
create table if not exists public.parrainages (
  filleul uuid primary key references auth.users(id) on delete cascade,
  parrain uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  check (filleul <> parrain)
);
create index if not exists parrainages_parrain on public.parrainages (parrain);
alter table public.parrainages enable row level security;
drop policy if exists "je vois mes parrainages ou admin" on public.parrainages;
create policy "je vois mes parrainages ou admin" on public.parrainages for select to authenticated
  using (parrain = (select auth.uid()) or filleul = (select auth.uid()) or public.est_admin());
revoke all on public.parrainages from anon;
grant select on public.parrainages to authenticated;

-- Enregistre le parrain d'un nouveau compte (code = 8 premiers caractères de l'id du parrain)
create or replace function public.kapsul_parrainer(code text) returns text
language plpgsql security definer set search_path = public as $$
declare moi uuid := auth.uid(); p uuid; nom text;
begin
  if moi is null or code !~ '^[0-9a-f]{8}$' then return null; end if;
  if exists (select 1 from public.parrainages where filleul = moi) then return null; end if;
  -- seulement pour un compte créé depuis moins de 14 jours
  if not exists (select 1 from auth.users where id = moi and created_at > now() - interval '14 days') then return null; end if;
  select id into p from auth.users where replace(id::text, '-', '') like code || '%' and id <> moi limit 2;
  if p is null then return null; end if;
  if (select count(*) from auth.users where replace(id::text, '-', '') like code || '%') <> 1 then return null; end if;
  insert into public.parrainages (filleul, parrain) values (moi, p) on conflict do nothing;
  select coalesce(nullif(pseudo, ''), prenom) into nom from public.joueurs where id = p;
  return coalesce(nom, 'un ami');
end $$;
revoke all on function public.kapsul_parrainer(text) from public, anon;
grant execute on function public.kapsul_parrainer(text) to authenticated;

create or replace function public.kapsul_mes_filleuls() returns integer
language sql security definer set search_path = public stable as $$
  select count(*)::integer from public.parrainages where parrain = auth.uid();
$$;
revoke all on function public.kapsul_mes_filleuls() from public, anon;
grant execute on function public.kapsul_mes_filleuls() to authenticated;

-- 2. Tournoi des collèges : XP de la semaine (lundi → dimanche), 3 000 XP max comptés par élève
create or replace function public.kapsul_cle_college(c text) returns text
language sql immutable as $$
  select trim(regexp_replace(regexp_replace(
    lower(translate(c, 'ÀÂÄÉÈÊËÎÏÔÖÙÛÜÇàâäéèêëîïôöùûüç''’-', 'aaaeeeeiioouuucaaaeeeeiioouuuc   ')),
    '^\s*(college|clg)\s+', ''), '[^a-z0-9]+', ' ', 'g'));
$$;

create or replace function public.kapsul_tournoi()
returns table (college text, eleves integer, points integer)
language sql security definer set search_path = public stable as $$
  with sem as (
    select j.id, j.college, public.kapsul_cle_college(j.college) as cle, least(sum(x.xp), 3000) as pts
    from public.xp_jours x join public.joueurs j on j.id = x.joueur
    where x.jour >= date_trunc('week', current_date)::date and not j.masque and char_length(trim(j.college)) >= 3
    group by j.id, j.college
  ), noms as (
    select cle, college, row_number() over (partition by cle order by count(*) desc, college) as r
    from sem group by cle, college
  )
  select n.college, count(*)::integer as eleves, sum(s.pts)::integer as points
  from sem s join noms n on n.cle = s.cle and n.r = 1
  where s.cle <> ''
  group by n.college
  order by points desc
  limit 500;
$$;
revoke all on function public.kapsul_tournoi() from public, anon;
grant execute on function public.kapsul_tournoi() to authenticated;

-- Vérification : doit afficher 1 ligne
select count(*) as table_ok from information_schema.tables where table_schema = 'public' and table_name = 'parrainages';
