-- Kapsul v16 : espace prof niveau 2
-- À lancer une fois dans Supabase (SQL Editor), après kapsul-v15.sql. Ne supprime aucune donnée.

-- 1. Nouveaux types de devoirs : automatismes 2027 et brevet blanc de classe
alter table public.devoirs_prof drop constraint if exists devoirs_prof_type_check;
alter table public.devoirs_prof add constraint devoirs_prof_type_check
  check (type in ('cours','quiz','exos','test','diag','perso','lecon','auto','blanc'));

-- 2. Devoir programmé (apparaît à une date et une heure) et durée d'un brevet blanc
alter table public.devoirs_prof add column if not exists visible_le timestamptz;
alter table public.devoirs_prof add column if not exists duree smallint;
alter table public.devoirs_prof drop constraint if exists devoirs_prof_duree_check;
alter table public.devoirs_prof add constraint devoirs_prof_duree_check check (duree is null or duree between 5 and 240);

-- 3. Note et commentaire du prof sur une copie (brevet blanc)
alter table public.devoirs_faits add column if not exists note_prof jsonb;
alter table public.devoirs_faits drop constraint if exists devoirs_faits_note_check;
alter table public.devoirs_faits add constraint devoirs_faits_note_check check (
  note_prof is null or (jsonb_typeof(note_prof) = 'object' and pg_column_size(note_prof) <= 2000));

drop policy if exists "le prof note" on public.devoirs_faits;
create policy "le prof note" on public.devoirs_faits for update to authenticated
  using (exists (select 1 from public.devoirs_prof d where d.id = devoir and d.prof = (select auth.uid())))
  with check (exists (select 1 from public.devoirs_prof d where d.id = devoir and d.prof = (select auth.uid())));

-- L'élève ne peut pas écrire la note du prof ; le prof ne peut changer que la note.
create or replace function public.kapsul_note_garde() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.note_prof := null;
    return new;
  end if;
  if (select auth.uid()) = old.joueur then
    new.note_prof := old.note_prof;
  else
    new.devoir := old.devoir; new.joueur := old.joueur; new.score := old.score; new.total := old.total;
    new.reponses := old.reponses; new.sorties := old.sorties; new.created_at := old.created_at;
  end if;
  return new;
end $$;
drop trigger if exists kapsul_note_garde on public.devoirs_faits;
create trigger kapsul_note_garde before insert or update on public.devoirs_faits
  for each row execute function public.kapsul_note_garde();

-- L'heure limite ne bloque que l'élève : le prof peut corriger après.
create or replace function public.kapsul_devoir_ouvert() returns trigger
language plpgsql security definer set search_path = public as $$
declare lim timestamptz;
begin
  if (select auth.uid()) is distinct from new.joueur then
    return new;
  end if;
  select limite into lim from public.devoirs_prof where id = new.devoir;
  if lim is not null and now() > lim + interval '3 minutes' then
    raise exception 'Devoir fermé : heure limite dépassée';
  end if;
  return new;
end $$;

-- 4. Banque de devoirs du prof (modèles réutilisables)
create table if not exists public.devoirs_modeles (
  id bigint generated always as identity primary key,
  prof uuid not null default auth.uid() references auth.users(id) on delete cascade,
  titre text not null check (char_length(titre) between 1 and 80),
  type text not null check (type in ('cours','quiz','exos','test','diag','perso','lecon','auto','blanc')),
  chap text not null default '' check (char_length(chap) <= 10),
  questions jsonb check (questions is null or (jsonb_typeof(questions) = 'array' and jsonb_array_length(questions) between 1 and 20 and octet_length(questions::text) <= 24000)),
  nb smallint check (nb is null or nb between 1 and 30),
  duree smallint check (duree is null or duree between 5 and 240),
  created_at timestamptz not null default now()
);
create index if not exists devoirs_modeles_prof on public.devoirs_modeles(prof);
alter table public.devoirs_modeles enable row level security;
drop policy if exists "ma banque" on public.devoirs_modeles;
create policy "ma banque" on public.devoirs_modeles for all to authenticated
  using ((select auth.uid()) = prof) with check ((select auth.uid()) = prof and public.est_prof());
grant select, insert, update, delete on public.devoirs_modeles to authenticated;

notify pgrst, 'reload schema';
