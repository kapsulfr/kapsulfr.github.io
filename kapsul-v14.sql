-- Kapsul v14 : espace prof amélioré
-- À lancer une fois dans Supabase (SQL Editor), après kapsul-v13.sql. Ne supprime aucune donnée.

-- 1. Détail des réponses d'un devoir (question, juste ou non, réponse donnée)
alter table public.devoirs_faits add column if not exists reponses jsonb;
alter table public.devoirs_faits drop constraint if exists devoirs_faits_reponses_check;
alter table public.devoirs_faits add constraint devoirs_faits_reponses_check check (
  reponses is null or (jsonb_typeof(reponses) = 'array' and jsonb_array_length(reponses) <= 30 and pg_column_size(reponses) <= 16000));

-- 2. Nouveau type de devoir : une mini-leçon
alter table public.devoirs_prof drop constraint if exists devoirs_prof_type_check;
alter table public.devoirs_prof add constraint devoirs_prof_type_check
  check (type in ('cours','quiz','exos','test','diag','perso','lecon'));

-- 3. Devoir donné seulement à certains élèves (groupe de besoin). Vide = toute la classe.
alter table public.devoirs_prof add column if not exists eleves uuid[];
alter table public.devoirs_prof drop constraint if exists devoirs_prof_eleves_check;
alter table public.devoirs_prof add constraint devoirs_prof_eleves_check
  check (eleves is null or cardinality(eleves) between 1 and 80);

-- 4. Classe archivée + date du message aux élèves
alter table public.classes_prof add column if not exists archivee boolean not null default false;
alter table public.classes_prof add column if not exists message_at timestamptz;
create or replace function public.kapsul_message_date() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.message is distinct from old.message then
    new.message_at := case when coalesce(new.message, '') = '' then null else now() end;
  end if;
  return new;
end $$;
drop trigger if exists kapsul_message_date on public.classes_prof;
create trigger kapsul_message_date before update on public.classes_prof
  for each row execute function public.kapsul_message_date();

-- 5. Le prof retire un élève de SA classe
create or replace function public.prof_retirer_eleve(c text, j uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.classes_prof where code = c and prof = auth.uid()) then
    raise exception 'Classe introuvable';
  end if;
  update public.joueurs set code_classe = '' where id = j and code_classe = c;
end $$;
revoke all on function public.prof_retirer_eleve(text, uuid) from public, anon;
grant execute on function public.prof_retirer_eleve(text, uuid) to authenticated;

-- 6. Le prof change le code de SA classe (élèves et devoirs suivent)
create or replace function public.prof_nouveau_code(c text, n text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.classes_prof where code = c and prof = auth.uid()) then
    raise exception 'Classe introuvable';
  end if;
  if n !~ '^[A-Z0-9]{6}$' then raise exception 'Code invalide'; end if;
  if exists (select 1 from public.classes_prof where code = n) then raise exception 'Ce code existe déjà'; end if;
  insert into public.classes_prof (code, prof, nom, college, objectif, message, message_at, archivee, created_at)
    select n, prof, nom, college, objectif, message, message_at, archivee, created_at from public.classes_prof where code = c;
  update public.devoirs_prof set code = n where code = c;
  update public.joueurs set code_classe = n where code_classe = c;
  if to_regclass('public.messages_admin') is not null then
    execute 'update public.messages_admin set cible = $1 where cible_type = ''classe'' and cible = $2' using n, c;
  end if;
  delete from public.classes_prof where code = c;
  return n;
end $$;
revoke all on function public.prof_nouveau_code(text, text) from public, anon;
grant execute on function public.prof_nouveau_code(text, text) to authenticated;
