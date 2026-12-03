-- Kapsul v8 : panneau administrateur (inscriptions, activité, signalements, annonce, suppression de compte, classes des profs, journal)
-- À lancer une seule fois dans Supabase → SQL Editor. Peut être relancé sans danger.

-- 0. Qui est l'administrateur
create or replace function public.est_admin() returns boolean
language sql stable set search_path = ''
as $$ select lower(coalesce(auth.jwt() ->> 'email', '')) = 'achatlothaire@gmail.com' $$;
grant execute on function public.est_admin() to authenticated, anon;

-- 1. Date d'inscription des élèves (pour la courbe des inscriptions)
alter table public.joueurs add column if not exists created_at timestamptz not null default now();
update public.joueurs j set created_at = u.created_at
  from auth.users u where u.id = j.id and u.created_at is not null and u.created_at < j.created_at;

create or replace function public.kapsul_garde_creation() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then new.created_at := now();
  else new.created_at := old.created_at; end if;
  return new;
end $$;
drop trigger if exists kapsul_garde_creation on public.joueurs;
create trigger kapsul_garde_creation before insert or update on public.joueurs
for each row execute function public.kapsul_garde_creation();

-- 2. Présence : un élève connecté est compté une fois par jour (aucune autre donnée)
create table if not exists public.presence (
  jour date not null default current_date,
  joueur uuid not null default auth.uid() references auth.users(id) on delete cascade,
  primary key (jour, joueur)
);
alter table public.presence enable row level security;
drop policy if exists "je signale ma presence" on public.presence;
drop policy if exists "admin lit la presence" on public.presence;
create policy "je signale ma presence" on public.presence for insert to authenticated
  with check ((select auth.uid()) = joueur and jour = current_date);
create policy "admin lit la presence" on public.presence for select to authenticated using (public.est_admin());
grant select, insert on public.presence to authenticated;

-- 3. Signalements d'erreurs (possibles sans compte, lisibles seulement par l'admin)
create table if not exists public.signalements (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  page text not null default '' check (char_length(page) <= 120),
  message text not null check (char_length(message) between 3 and 1000),
  appareil text not null default '' check (char_length(appareil) <= 200),
  qui uuid default auth.uid() references auth.users(id) on delete set null,
  traite boolean not null default false
);
alter table public.signalements enable row level security;
drop policy if exists "tout le monde signale" on public.signalements;
drop policy if exists "admin lit les signalements" on public.signalements;
drop policy if exists "admin traite les signalements" on public.signalements;
drop policy if exists "admin supprime les signalements" on public.signalements;
create policy "tout le monde signale" on public.signalements for insert to anon, authenticated
  with check (traite = false and (qui is null or qui = (select auth.uid())));
create policy "admin lit les signalements" on public.signalements for select to authenticated using (public.est_admin());
create policy "admin traite les signalements" on public.signalements for update to authenticated using (public.est_admin()) with check (public.est_admin());
create policy "admin supprime les signalements" on public.signalements for delete to authenticated using (public.est_admin());
grant insert on public.signalements to anon, authenticated;
grant select, update, delete on public.signalements to authenticated;

create or replace function public.kapsul_limite_signalement() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if (select count(*) from public.signalements where created_at > now() - interval '1 day') >= 300 then
    raise exception 'trop de signalements aujourd''hui';
  end if;
  if new.qui is not null and (select count(*) from public.signalements where qui = new.qui and created_at > now() - interval '1 day') >= 10 then
    raise exception 'limite de 10 signalements par jour';
  end if;
  new.created_at := now(); new.traite := false;
  return new;
end $$;
drop trigger if exists kapsul_limite_signalement on public.signalements;
create trigger kapsul_limite_signalement before insert on public.signalements
for each row execute function public.kapsul_limite_signalement();

-- 4. Annonce affichée à tous les visiteurs
create table if not exists public.annonces (
  id bigint generated always as identity primary key,
  texte text not null check (char_length(texte) between 1 and 200),
  lien text not null default '' check (char_length(lien) <= 200),
  actif boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.annonces enable row level security;
drop policy if exists "annonces lisibles" on public.annonces;
drop policy if exists "admin ecrit les annonces" on public.annonces;
drop policy if exists "admin modifie les annonces" on public.annonces;
drop policy if exists "admin supprime les annonces" on public.annonces;
create policy "annonces lisibles" on public.annonces for select to anon, authenticated using (actif or public.est_admin());
create policy "admin ecrit les annonces" on public.annonces for insert to authenticated with check (public.est_admin());
create policy "admin modifie les annonces" on public.annonces for update to authenticated using (public.est_admin()) with check (public.est_admin());
create policy "admin supprime les annonces" on public.annonces for delete to authenticated using (public.est_admin());
grant select on public.annonces to anon;
grant select, insert, update, delete on public.annonces to authenticated;

-- 5. Journal des actions de l'admin
create table if not exists public.admin_journal (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  action text not null check (char_length(action) between 1 and 40),
  cible text not null default '' check (char_length(cible) <= 120),
  detail text not null default '' check (char_length(detail) <= 300)
);
alter table public.admin_journal enable row level security;
drop policy if exists "admin journal" on public.admin_journal;
create policy "admin journal" on public.admin_journal for all to authenticated using (public.est_admin()) with check (public.est_admin());
grant select, insert, delete on public.admin_journal to authenticated;

-- 6. Supprimer un compte (faux compte ou demande d'un élève)
create or replace function public.admin_supprimer(cible uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare p text;
begin
  if not public.est_admin() then raise exception 'interdit'; end if;
  if cible = (select auth.uid()) then raise exception 'tu ne peux pas supprimer ton propre compte ici'; end if;
  select prenom || ' · ' || coalesce(college, '') into p from public.joueurs where id = cible;
  delete from auth.users where id = cible;
  insert into public.admin_journal(action, cible, detail) values ('suppression', coalesce(p, cible::text), 'compte supprimé');
end $$;
revoke all on function public.admin_supprimer(uuid) from public, anon;
grant execute on function public.admin_supprimer(uuid) to authenticated;

-- 7. Statistiques pour l'admin
create or replace function public.admin_inscriptions(jours integer default 90) returns table(jour date, n bigint)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.est_admin() then raise exception 'interdit'; end if;
  return query select (j.created_at at time zone 'Europe/Paris')::date as jour, count(*) as n
    from public.joueurs j where j.created_at > now() - make_interval(days => least(greatest(jours, 7), 730))
    group by 1 order by 1;
end $$;
create or replace function public.admin_activite(jours integer default 30) returns table(jour date, n bigint)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.est_admin() then raise exception 'interdit'; end if;
  return query select p.jour, count(*) as n from public.presence p
    where p.jour > current_date - least(greatest(jours, 7), 365) group by 1 order by 1;
end $$;
create or replace function public.admin_classes() returns table(code text, nom text, college text, prof_email text, eleves bigint, devoirs bigint, rendus bigint, created_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.est_admin() then raise exception 'interdit'; end if;
  return query select c.code, c.nom, c.college, u.email::text,
    (select count(*) from public.joueurs j where j.code_classe = c.code),
    (select count(*) from public.devoirs_prof d where d.code = c.code),
    (select count(*) from public.devoirs_faits f join public.devoirs_prof d on d.id = f.devoir where d.code = c.code),
    c.created_at
    from public.classes_prof c left join auth.users u on u.id = c.prof order by c.created_at desc;
end $$;
revoke all on function public.admin_inscriptions(integer) from public, anon;
revoke all on function public.admin_activite(integer) from public, anon;
revoke all on function public.admin_classes() from public, anon;
grant execute on function public.admin_inscriptions(integer) to authenticated;
grant execute on function public.admin_activite(integer) to authenticated;
grant execute on function public.admin_classes() to authenticated;

-- 8. Les actions de modération existantes s'inscrivent aussi au journal
create or replace function public.admin_moderer(cible uuid, nouveau_prenom text, cacher boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare p text;
begin
  if not public.est_admin() then raise exception 'interdit'; end if;
  select prenom into p from public.joueurs where id = cible;
  update public.joueurs
    set prenom = coalesce(nullif(trim(nouveau_prenom), ''), prenom),
        pseudo = case when nullif(trim(nouveau_prenom), '') is not null then '' else pseudo end,
        masque = coalesce(cacher, masque)
    where id = cible;
  insert into public.admin_journal(action, cible, detail) values (
    case when nullif(trim(nouveau_prenom), '') is not null then 'renommage' when cacher then 'masquage' else 'démasquage' end,
    coalesce(p, cible::text),
    case when nullif(trim(nouveau_prenom), '') is not null then 'nouveau prénom : ' || trim(nouveau_prenom) else '' end);
end $$;
