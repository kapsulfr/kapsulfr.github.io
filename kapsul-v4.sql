-- Kapsul v4 : duels, partages, fil d'activité, défi de la semaine, objectif et message de classe
-- À coller dans Supabase : SQL Editor → New query → Run

-- Nouvelles infos sur le profil public
alter table public.joueurs add column if not exists pseudo text not null default '' check (char_length(pseudo) <= 20);
alter table public.joueurs add column if not exists titre text not null default '' check (char_length(titre) <= 30);
alter table public.joueurs add column if not exists q_sem integer not null default 0;
alter table public.joueurs add column if not exists stats jsonb not null default '{}'::jsonb;
alter table public.joueurs add column if not exists faibles jsonb not null default '[]'::jsonb;

-- La modération peut aussi effacer un pseudo
create or replace function public.admin_moderer(cible uuid, nouveau_prenom text, cacher boolean) returns void
language plpgsql security definer set search_path = ''
as '
begin
  if coalesce(auth.jwt() ->> ''email'', '''') <> ''achatlothaire@gmail.com'' then
    raise exception ''interdit'';
  end if;
  update public.joueurs
    set prenom = coalesce(nullif(trim(nouveau_prenom), ''''), prenom),
        pseudo = case when nullif(trim(nouveau_prenom), '''') is not null then '''' else pseudo end,
        masque = coalesce(cacher, masque)
    where id = cible;
end';

-- Objectif et message de classe (réglés par le prof)
alter table public.classes_prof add column if not exists objectif integer not null default 0 check (objectif between 0 and 100000);
alter table public.classes_prof add column if not exists message text not null default '' check (char_length(message) <= 200);
drop policy if exists "prof modifie" on public.classes_prof;
create policy "prof modifie" on public.classes_prof for update to authenticated using ((select auth.uid()) = prof) with check ((select auth.uid()) = prof);
grant update on public.classes_prof to authenticated;

-- Quiz précis en devoir : nombre de questions + résultats
alter table public.devoirs_prof add column if not exists nb smallint not null default 10 check (nb between 5 and 30);
create table if not exists public.devoirs_faits (
  devoir bigint not null references public.devoirs_prof(id) on delete cascade,
  joueur uuid not null default auth.uid() references auth.users(id) on delete cascade,
  score smallint not null check (score >= 0),
  total smallint not null check (total between 1 and 30),
  created_at timestamptz not null default now(),
  primary key (devoir, joueur)
);
alter table public.devoirs_faits enable row level security;
drop policy if exists "resultats visibles" on public.devoirs_faits;
drop policy if exists "je rends" on public.devoirs_faits;
drop policy if exists "je corrige mon rendu" on public.devoirs_faits;
create policy "resultats visibles" on public.devoirs_faits for select to authenticated using (
  (select auth.uid()) = joueur or exists (select 1 from public.devoirs_prof d where d.id = devoir and d.prof = (select auth.uid())));
create policy "je rends" on public.devoirs_faits for insert to authenticated with check ((select auth.uid()) = joueur and score <= total);
create policy "je corrige mon rendu" on public.devoirs_faits for update to authenticated using ((select auth.uid()) = joueur) with check ((select auth.uid()) = joueur and score <= total);
grant select, insert, update on public.devoirs_faits to authenticated;

-- Duels entre amis
create table if not exists public.duels (
  id bigint generated always as identity primary key,
  de uuid not null default auth.uid() references auth.users(id) on delete cascade,
  a uuid not null references auth.users(id) on delete cascade,
  graine text not null check (char_length(graine) between 4 and 20),
  matiere text not null default 'x' check (char_length(matiere) <= 2),
  score_de smallint check (score_de between 0 and 10),
  score_a smallint check (score_a between 0 and 10),
  created_at timestamptz not null default now()
);
alter table public.duels enable row level security;
drop policy if exists "mes duels" on public.duels;
drop policy if exists "je lance un duel" on public.duels;
drop policy if exists "je joue mon duel" on public.duels;
drop policy if exists "je supprime mon duel" on public.duels;
create policy "mes duels" on public.duels for select to authenticated using ((select auth.uid()) in (de, a));
create policy "je lance un duel" on public.duels for insert to authenticated with check ((select auth.uid()) = de and de <> a and score_a is null);
create policy "je joue mon duel" on public.duels for update to authenticated using ((select auth.uid()) in (de, a)) with check ((select auth.uid()) in (de, a));
create policy "je supprime mon duel" on public.duels for delete to authenticated using ((select auth.uid()) in (de, a));
grant select, insert, update, delete on public.duels to authenticated;

create or replace function public.kapsul_duel() returns trigger
language plpgsql set search_path = ''
as '
begin
  if tg_op = ''INSERT'' then
    if (select count(*) from public.duels where de = new.de and created_at > now() - interval ''1 day'') >= 15 then
      raise exception ''limite de 15 duels par jour'';
    end if;
    return new;
  end if;
  new.de := old.de; new.a := old.a; new.graine := old.graine; new.matiere := old.matiere; new.created_at := old.created_at;
  if (select auth.uid()) = old.de then
    new.score_a := old.score_a;
    if old.score_de is not null then new.score_de := old.score_de; end if;
  else
    new.score_de := old.score_de;
    if old.score_a is not null then new.score_a := old.score_a; end if;
  end if;
  return new;
end';
drop trigger if exists kapsul_duel on public.duels;
create trigger kapsul_duel before insert or update on public.duels
for each row execute function public.kapsul_duel();

-- Fiches et quiz partagés avec la classe
create table if not exists public.partages (
  id bigint generated always as identity primary key,
  de uuid not null default auth.uid() references auth.users(id) on delete cascade,
  prenom text not null check (char_length(prenom) between 1 and 20),
  college text not null default '' check (char_length(college) <= 60),
  classe text not null default '' check (char_length(classe) <= 10),
  type text not null check (type in ('fiche','quiz')),
  titre text not null check (char_length(titre) between 1 and 80),
  data jsonb not null check (pg_column_size(data) <= 20000),
  created_at timestamptz not null default now()
);
alter table public.partages enable row level security;
drop policy if exists "partages lisibles" on public.partages;
drop policy if exists "je partage" on public.partages;
drop policy if exists "je retire" on public.partages;
create policy "partages lisibles" on public.partages for select to authenticated using (true);
create policy "je partage" on public.partages for insert to authenticated with check ((select auth.uid()) = de);
create policy "je retire" on public.partages for delete to authenticated using ((select auth.uid()) = de);
grant select, insert, delete on public.partages to authenticated;

create or replace function public.kapsul_limite_partage() returns trigger
language plpgsql set search_path = ''
as '
begin
  if (select count(*) from public.partages where de = new.de and created_at > now() - interval ''1 day'') >= 10 then
    raise exception ''limite de 10 partages par jour'';
  end if;
  return new;
end';
drop trigger if exists kapsul_limite_partage on public.partages;
create trigger kapsul_limite_partage before insert on public.partages
for each row execute function public.kapsul_limite_partage();

-- Fil d'activité (événements automatiques, aucun texte libre)
create table if not exists public.activite (
  id bigint generated always as identity primary key,
  qui uuid not null default auth.uid() references auth.users(id) on delete cascade,
  type smallint not null check (type between 0 and 20),
  valeur integer not null default 0,
  info text not null default '' check (char_length(info) <= 80),
  created_at timestamptz not null default now()
);
alter table public.activite enable row level security;
drop policy if exists "activite lisible" on public.activite;
drop policy if exists "j ajoute mon activite" on public.activite;
drop policy if exists "j efface mon activite" on public.activite;
create policy "activite lisible" on public.activite for select to authenticated using (true);
create policy "j ajoute mon activite" on public.activite for insert to authenticated with check ((select auth.uid()) = qui);
create policy "j efface mon activite" on public.activite for delete to authenticated using ((select auth.uid()) = qui);
grant select, insert, delete on public.activite to authenticated;

create or replace function public.kapsul_limite_activite() returns trigger
language plpgsql set search_path = ''
as '
begin
  if (select count(*) from public.activite where qui = new.qui and created_at > now() - interval ''1 day'') >= 30 then
    raise exception ''limite d activite'';
  end if;
  return new;
end';
drop trigger if exists kapsul_limite_activite on public.activite;
create trigger kapsul_limite_activite before insert on public.activite
for each row execute function public.kapsul_limite_activite();

-- Défi Kapsul de la semaine (une seule tentative par semaine)
create table if not exists public.defi_sem (
  semaine text not null check (char_length(semaine) <= 10),
  joueur uuid not null default auth.uid() references auth.users(id) on delete cascade,
  score smallint not null check (score between 0 and 10),
  temps integer not null check (temps between 0 and 3600),
  created_at timestamptz not null default now(),
  primary key (semaine, joueur)
);
alter table public.defi_sem enable row level security;
drop policy if exists "defi lisible" on public.defi_sem;
drop policy if exists "je joue le defi" on public.defi_sem;
create policy "defi lisible" on public.defi_sem for select to authenticated using (true);
create policy "je joue le defi" on public.defi_sem for insert to authenticated with check ((select auth.uid()) = joueur);
grant select, insert on public.defi_sem to authenticated;
