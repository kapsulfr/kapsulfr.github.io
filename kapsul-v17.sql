-- Kapsul v17 : panneau admin niveau 2
-- À lancer une fois dans Supabase (SQL Editor), après kapsul-v16.sql. Ne supprime aucune donnée.

-- 1. Erreurs du site remontées automatiquement (sans donnée personnelle)
create table if not exists public.erreurs_js (
  id bigint generated always as identity primary key,
  jour date not null default current_date,
  msg text not null check (char_length(msg) between 1 and 300),
  page text not null default '' check (char_length(page) <= 40),
  ver text not null default '' check (char_length(ver) <= 20),
  mobile boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists erreurs_js_jour on public.erreurs_js(jour);
alter table public.erreurs_js enable row level security;
drop policy if exists "admin lit les erreurs" on public.erreurs_js;
create policy "admin lit les erreurs" on public.erreurs_js for select to authenticated using (public.est_admin());
drop policy if exists "admin supprime les erreurs" on public.erreurs_js;
create policy "admin supprime les erreurs" on public.erreurs_js for delete to authenticated using (public.est_admin());
grant select, delete on public.erreurs_js to authenticated;

create or replace function public.log_erreur(p_msg text, p_page text default '', p_ver text default '', p_mobile boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_msg is null or char_length(trim(p_msg)) = 0 then return; end if;
  if (select count(*) from public.erreurs_js where created_at > now() - interval '1 minute') > 300 then return; end if;
  insert into public.erreurs_js(msg, page, ver, mobile)
    values (left(trim(p_msg), 300), left(coalesce(p_page,''), 40), left(coalesce(p_ver,''), 20), coalesce(p_mobile,false));
  if random() < 0.01 then delete from public.erreurs_js where jour < current_date - 60; end if;
end $$;
revoke all on function public.log_erreur(text,text,text,boolean) from public;
grant execute on function public.log_erreur(text,text,text,boolean) to anon, authenticated;

-- 2. Versions installées (un appareil compte au plus une fois par jour)
create table if not exists public.versions_vues (
  jour date not null default current_date,
  ver text not null check (char_length(ver) between 1 and 20),
  n integer not null default 0,
  primary key (jour, ver)
);
alter table public.versions_vues enable row level security;
drop policy if exists "admin lit les versions" on public.versions_vues;
create policy "admin lit les versions" on public.versions_vues for select to authenticated using (public.est_admin());
grant select on public.versions_vues to authenticated;

create or replace function public.log_version(p_ver text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_ver is null or p_ver !~ '^[0-9A-Za-z.-]{1,20}$' then return; end if;
  insert into public.versions_vues(jour, ver, n) values (current_date, p_ver, 1)
    on conflict (jour, ver) do update set n = public.versions_vues.n + 1;
  if random() < 0.01 then delete from public.versions_vues where jour < current_date - 90; end if;
end $$;
revoke all on function public.log_version(text) from public;
grant execute on function public.log_version(text) to anon, authenticated;

-- 3. Entonnoir d'inscription (chiffres globaux, réservés à l'admin)
create or replace function public.admin_entonnoir(jours integer default 30) returns json
language plpgsql stable security definer set search_path = public, auth as $$
declare d0 timestamptz := now() - make_interval(days => greatest(1, least(coalesce(jours,30), 365)));
begin
  if not public.est_admin() then raise exception 'Réservé à l''admin'; end if;
  return json_build_object(
    'visiteurs', (select count(*) from public.visites where created_at >= d0 and nouvelle),
    'comptes', (select count(*) from auth.users u where u.created_at >= d0),
    'confirmes', (select count(*) from auth.users u where u.created_at >= d0 and u.email_confirmed_at is not null),
    'profils', (select count(*) from auth.users u join public.joueurs j on j.id = u.id where u.created_at >= d0),
    'revises', (select count(*) from auth.users u join public.joueurs j on j.id = u.id where u.created_at >= d0 and j.xp > 0),
    'revenus', (select count(*) from auth.users u join public.joueurs j on j.id = u.id where u.created_at >= d0 and j.updated_at >= u.created_at + interval '7 days')
  );
end $$;
revoke all on function public.admin_entonnoir(integer) from public, anon;
grant execute on function public.admin_entonnoir(integer) to authenticated;

-- 4. Signalements suivis : nouveau → en cours → corrigé → répondu
alter table public.signalements add column if not exists statut text not null default 'nouveau';
alter table public.signalements drop constraint if exists signalements_statut_check;
alter table public.signalements add constraint signalements_statut_check check (statut in ('nouveau','en_cours','corrige','repondu'));
alter table public.signalements add column if not exists note text not null default '';
alter table public.signalements drop constraint if exists signalements_note_check;
alter table public.signalements add constraint signalements_note_check check (char_length(note) <= 300);
update public.signalements set statut = 'corrige' where traite and statut = 'nouveau';

-- 5. Profs actifs (nombre seulement)
create or replace function public.admin_profs_actifs(jours integer default 7) returns integer
language sql stable security definer set search_path = public as $$
  select case when public.est_admin() then
    (select count(distinct prof)::int from public.devoirs_prof where created_at >= now() - make_interval(days => greatest(1, least(coalesce(jours,7), 90))))
  else null end
$$;
revoke all on function public.admin_profs_actifs(integer) from public, anon;
grant execute on function public.admin_profs_actifs(integer) to authenticated;

notify pgrst, 'reload schema';
