-- Kapsul v13 : panneau admin
-- XP par jour, messages, blocages, demandes d'accès prof, visites anonymes, questions ratées.
-- Le fichier peut être relancé sans risque.

-- 1. Historique de l'XP jour par jour (rempli automatiquement)
create table if not exists public.xp_jours (
  joueur uuid not null references auth.users(id) on delete cascade,
  jour date not null default current_date,
  xp integer not null default 0,
  primary key (joueur, jour)
);
alter table public.xp_jours enable row level security;
drop policy if exists "admin ou soi lit xp_jours" on public.xp_jours;
create policy "admin ou soi lit xp_jours" on public.xp_jours for select to authenticated
  using (public.est_admin() or joueur = (select auth.uid()));
grant select on public.xp_jours to authenticated;

create or replace function public.kapsul_xp_jour() returns trigger
language plpgsql security definer set search_path = public as $$
declare d integer;
begin
  d := new.xp - coalesce(case when tg_op = 'UPDATE' then old.xp end, 0);
  if d > 0 then
    insert into public.xp_jours(joueur, jour, xp) values (new.id, current_date, least(d, 5000))
    on conflict (joueur, jour) do update set xp = public.xp_jours.xp + least(excluded.xp, 5000);
  end if;
  return new;
end $$;
drop trigger if exists kapsul_xp_jour on public.joueurs;
create trigger kapsul_xp_jour after insert or update of xp on public.joueurs
  for each row execute function public.kapsul_xp_jour();

-- 2. Messages de l'admin (à un élève, une classe, un collège ou tout le monde)
create table if not exists public.messages_admin (
  id bigint generated always as identity primary key,
  cible_type text not null check (cible_type in ('eleve','classe','college','tous')),
  cible text not null default '' check (char_length(cible) <= 80),
  texte text not null check (char_length(texte) between 1 and 500),
  lien text not null default '' check (char_length(lien) <= 200),
  created_at timestamptz not null default now(),
  expire timestamptz not null default now() + interval '30 days'
);
create table if not exists public.messages_lus (
  message bigint not null references public.messages_admin(id) on delete cascade,
  joueur uuid not null default auth.uid() references auth.users(id) on delete cascade,
  lu_at timestamptz not null default now(),
  primary key (message, joueur)
);
alter table public.messages_admin enable row level security;
alter table public.messages_lus enable row level security;
drop policy if exists "admin gere les messages" on public.messages_admin;
drop policy if exists "je lis mes messages" on public.messages_admin;
create policy "admin gere les messages" on public.messages_admin for all to authenticated
  using (public.est_admin()) with check (public.est_admin());
create policy "je lis mes messages" on public.messages_admin for select to authenticated using (
  expire > now() and (
    cible_type = 'tous'
    or (cible_type = 'eleve' and cible = (select auth.uid())::text)
    or (cible_type = 'classe' and cible <> '' and cible = (select j.code_classe from public.joueurs j where j.id = (select auth.uid())))
    or (cible_type = 'college' and cible <> '' and lower(cible) = lower((select j.college from public.joueurs j where j.id = (select auth.uid()))))
  ));
drop policy if exists "je marque lu" on public.messages_lus;
drop policy if exists "admin ou soi lit messages_lus" on public.messages_lus;
create policy "je marque lu" on public.messages_lus for insert to authenticated with check (joueur = (select auth.uid()));
create policy "admin ou soi lit messages_lus" on public.messages_lus for select to authenticated
  using (public.est_admin() or joueur = (select auth.uid()));
grant select, insert, update, delete on public.messages_admin to authenticated;
grant select, insert on public.messages_lus to authenticated;

-- 3. Blocage de comptes
create table if not exists public.blocages (
  joueur uuid primary key references auth.users(id) on delete cascade,
  jusqu timestamptz,
  raison text not null default '' check (char_length(raison) <= 200),
  created_at timestamptz not null default now()
);
alter table public.blocages enable row level security;
drop policy if exists "admin gere les blocages" on public.blocages;
drop policy if exists "je vois mon blocage" on public.blocages;
create policy "admin gere les blocages" on public.blocages for all to authenticated
  using (public.est_admin()) with check (public.est_admin());
create policy "je vois mon blocage" on public.blocages for select to authenticated using (joueur = (select auth.uid()));
grant select, insert, update, delete on public.blocages to authenticated;

create or replace function public.est_bloque(u uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.blocages b where b.joueur = u and (b.jusqu is null or b.jusqu > now()))
$$;
create or replace function public.kapsul_refus_bloque() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.est_admin() and public.est_bloque(auth.uid()) then
    raise exception 'Compte suspendu';
  end if;
  return coalesce(new, old);
end $$;
do $$ declare t text; begin
  foreach t in array array['joueurs','devoirs_faits','activite','duels','encouragements','partages','classes_prof','devoirs_prof'] loop
    if to_regclass('public.'||t) is not null then
      execute format('drop trigger if exists kapsul_refus_bloque on public.%I', t);
      execute format('create trigger kapsul_refus_bloque before insert or update on public.%I for each row execute function public.kapsul_refus_bloque()', t);
    end if;
  end loop;
end $$;

-- 4. Demandes d'accès prof
create table if not exists public.demandes_prof (
  id bigint generated always as identity primary key,
  user_id uuid not null unique default auth.uid() references auth.users(id) on delete cascade,
  email text not null check (char_length(email) between 3 and 120),
  nom text not null check (char_length(nom) between 1 and 60),
  college text not null default '' check (char_length(college) <= 80),
  message text not null default '' check (char_length(message) <= 300),
  statut text not null default 'attente' check (statut in ('attente','acceptee','refusee')),
  created_at timestamptz not null default now(),
  traite_at timestamptz
);
alter table public.demandes_prof enable row level security;
drop policy if exists "je demande l acces prof" on public.demandes_prof;
drop policy if exists "admin ou soi lit les demandes" on public.demandes_prof;
drop policy if exists "admin traite les demandes" on public.demandes_prof;
drop policy if exists "admin ou soi efface la demande" on public.demandes_prof;
create policy "je demande l acces prof" on public.demandes_prof for insert to authenticated with check (
  user_id = (select auth.uid()) and statut = 'attente'
  and email = lower(coalesce(auth.jwt() ->> 'email', '')));
create policy "admin ou soi lit les demandes" on public.demandes_prof for select to authenticated
  using (public.est_admin() or user_id = (select auth.uid()));
create policy "admin traite les demandes" on public.demandes_prof for update to authenticated
  using (public.est_admin()) with check (public.est_admin());
create policy "admin ou soi efface la demande" on public.demandes_prof for delete to authenticated
  using (public.est_admin() or user_id = (select auth.uid()));
grant select, insert, update, delete on public.demandes_prof to authenticated;

create or replace function public.admin_accepter_prof(d bigint) returns void
language plpgsql security definer set search_path = public as $$
declare r public.demandes_prof;
begin
  if not public.est_admin() then raise exception 'Réservé à l''admin'; end if;
  select * into r from public.demandes_prof where id = d;
  if r.id is null then raise exception 'Demande introuvable'; end if;
  insert into public.profs_autorises(email, nom) values (lower(r.email), left(r.nom, 60))
    on conflict (email) do update set nom = excluded.nom;
  update public.demandes_prof set statut = 'acceptee', traite_at = now() where id = d;
  insert into public.admin_journal(action, cible, detail) values ('prof accepté', r.email, r.nom || ' · ' || r.college);
end $$;
revoke all on function public.admin_accepter_prof(bigint) from public, anon;
grant execute on function public.admin_accepter_prof(bigint) to authenticated;

-- 5. Visites anonymes (page ouverte, d'où vient le visiteur, heure) : aucun identifiant enregistré
create table if not exists public.visites (
  id bigint generated always as identity primary key,
  jour date not null default current_date,
  heure smallint not null,
  dow smallint not null,
  page text not null check (char_length(page) between 1 and 40),
  source text not null default '' check (char_length(source) <= 20),
  mobile boolean not null default false,
  nouvelle boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists visites_jour on public.visites(jour);
alter table public.visites enable row level security;
drop policy if exists "admin lit les visites" on public.visites;
create policy "admin lit les visites" on public.visites for select to authenticated using (public.est_admin());
grant select on public.visites to authenticated;

create or replace function public.log_visite(p_page text, p_source text default '', p_mobile boolean default false, p_new boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare t timestamp := now() at time zone 'Europe/Paris';
begin
  if p_page is null or p_page !~ '^[a-z0-9:-]{1,40}$' then return; end if;
  if coalesce(p_source,'') !~ '^[a-z]{0,20}$' then p_source := 'autre'; end if;
  if (select count(*) from public.visites where created_at > now() - interval '1 minute') > 1500 then return; end if;
  insert into public.visites(jour, heure, dow, page, source, mobile, nouvelle)
    values (t::date, extract(hour from t)::smallint, extract(isodow from t)::smallint, p_page, coalesce(p_source,''), coalesce(p_mobile,false), coalesce(p_new,false));
  if random() < 0.002 then delete from public.visites where jour < current_date - 180; end if;
end $$;
revoke all on function public.log_visite(text,text,boolean,boolean) from public;
grant execute on function public.log_visite(text,text,boolean,boolean) to anon, authenticated;

create or replace function public.admin_visites(jours integer default 30) returns json
language plpgsql stable security definer set search_path = public as $$
declare dmin date := current_date - greatest(1, least(coalesce(jours,30), 180)) + 1;
begin
  if not public.est_admin() then raise exception 'Réservé à l''admin'; end if;
  return json_build_object(
    'total', (select count(*) from public.visites where jour >= dmin),
    'arrivees', (select count(*) from public.visites where jour >= dmin and nouvelle),
    'mobile', (select count(*) from public.visites where jour >= dmin and mobile),
    'pages', (select coalesce(json_agg(x), '[]') from (select page, count(*) n from public.visites where jour >= dmin group by page order by n desc limit 25) x),
    'sources', (select coalesce(json_agg(x), '[]') from (select source, count(*) n from public.visites where jour >= dmin and nouvelle group by source order by n desc) x),
    'heures', (select coalesce(json_agg(x), '[]') from (select dow, heure, count(*) n from public.visites where jour >= dmin group by dow, heure) x),
    'jours', (select coalesce(json_agg(x), '[]') from (select jour, count(*) n from public.visites where jour >= dmin group by jour order by jour) x)
  );
end $$;
revoke all on function public.admin_visites(integer) from public, anon;
grant execute on function public.admin_visites(integer) to authenticated;

-- 6. Questions de quiz les plus ratées (compteurs anonymes)
create table if not exists public.quiz_stats (
  h text primary key check (char_length(h) between 1 and 40),
  q text not null default '' check (char_length(q) <= 300),
  chap text not null default '' check (char_length(chap) <= 20),
  vu integer not null default 0,
  rate integer not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.quiz_stats enable row level security;
drop policy if exists "admin lit quiz_stats" on public.quiz_stats;
create policy "admin lit quiz_stats" on public.quiz_stats for select to authenticated using (public.est_admin());
grant select on public.quiz_stats to authenticated;

create or replace function public.log_reponses(r jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare x jsonb;
begin
  if r is null or jsonb_typeof(r) <> 'array' or jsonb_array_length(r) > 40 then return; end if;
  for x in select * from jsonb_array_elements(r) loop
    if jsonb_typeof(x->'h') = 'string' and (x->>'h') ~ '^[a-z0-9]{1,40}$' then
      insert into public.quiz_stats(h, q, chap, vu, rate)
        values (x->>'h', left(coalesce(x->>'q',''), 300), left(coalesce(x->>'c',''), 20), 1, case when (x->>'ok') = 'true' then 0 else 1 end)
      on conflict (h) do update set vu = public.quiz_stats.vu + 1,
        rate = public.quiz_stats.rate + case when (x->>'ok') = 'true' then 0 else 1 end,
        q = case when public.quiz_stats.q = '' then excluded.q else public.quiz_stats.q end,
        chap = case when public.quiz_stats.chap = '' then excluded.chap else public.quiz_stats.chap end,
        updated_at = now();
    end if;
  end loop;
end $$;
revoke all on function public.log_reponses(jsonb) from public;
grant execute on function public.log_reponses(jsonb) to anon, authenticated;

notify pgrst, 'reload schema';
