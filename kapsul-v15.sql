-- Kapsul v15 : un élève peut être dans plusieurs classes
-- À lancer une fois dans Supabase (SQL Editor), après kapsul-v14.sql. Ne supprime aucune donnée.
-- joueurs.code_classe reste la « première classe » pour que les anciennes versions du site marchent encore.

-- 1. Les inscriptions : une ligne par (classe, élève)
create table if not exists public.classe_membres (
  code text not null references public.classes_prof(code) on delete cascade on update cascade,
  joueur uuid not null references public.joueurs(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (code, joueur)
);
create index if not exists classe_membres_joueur on public.classe_membres(joueur);
alter table public.classe_membres enable row level security;

-- 2. Reprendre les élèves déjà inscrits
insert into public.classe_membres (code, joueur)
  select j.code_classe, j.id from public.joueurs j
  where coalesce(j.code_classe, '') <> '' and exists (select 1 from public.classes_prof c where c.code = j.code_classe)
on conflict do nothing;

-- 3. Qui voit et qui modifie (12 classes au maximum par élève)
create or replace function public.kapsul_nb_classes(u uuid) returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.classe_membres where joueur = u
$$;
revoke all on function public.kapsul_nb_classes(uuid) from public, anon;
grant execute on function public.kapsul_nb_classes(uuid) to authenticated;

drop policy if exists "je vois mes classes" on public.classe_membres;
create policy "je vois mes classes" on public.classe_membres for select to authenticated
  using ((select auth.uid()) = joueur
     or exists (select 1 from public.classes_prof c where c.code = classe_membres.code and c.prof = (select auth.uid())));

drop policy if exists "je rejoins une classe" on public.classe_membres;
create policy "je rejoins une classe" on public.classe_membres for insert to authenticated
  with check ((select auth.uid()) = joueur
     and exists (select 1 from public.classes_prof c where c.code = classe_membres.code and not coalesce(c.archivee, false))
     and public.kapsul_nb_classes((select auth.uid())) < 12);

drop policy if exists "je quitte ou le prof retire" on public.classe_membres;
create policy "je quitte ou le prof retire" on public.classe_membres for delete to authenticated
  using ((select auth.uid()) = joueur
     or exists (select 1 from public.classes_prof c where c.code = classe_membres.code and c.prof = (select auth.uid())));

grant select, insert, delete on public.classe_membres to authenticated;

-- 4. Les anciennes versions du site remplissent encore joueurs.code_classe : on crée l'inscription toute seule
create or replace function public.kapsul_code_classe_membre() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.code_classe, '') <> ''
     and (tg_op = 'INSERT' or new.code_classe is distinct from old.code_classe)
     and exists (select 1 from public.classes_prof c where c.code = new.code_classe) then
    insert into public.classe_membres (code, joueur) values (new.code_classe, new.id) on conflict do nothing;
  end if;
  return new;
end $$;
drop trigger if exists kapsul_code_classe_membre on public.joueurs;
create trigger kapsul_code_classe_membre after insert or update of code_classe on public.joueurs
  for each row execute function public.kapsul_code_classe_membre();
drop trigger if exists kapsul_code_classe_membre_ins on public.joueurs;

-- 5. Retirer un élève : l'inscription et, si c'était sa première classe, le code
create or replace function public.prof_retirer_eleve(c text, j uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.classes_prof where code = c and prof = auth.uid()) then
    raise exception 'Classe introuvable';
  end if;
  delete from public.classe_membres where code = c and joueur = j;
  update public.joueurs set code_classe = '' where id = j and code_classe = c;
end $$;
revoke all on function public.prof_retirer_eleve(text, uuid) from public, anon;
grant execute on function public.prof_retirer_eleve(text, uuid) to authenticated;

-- 6. Nouveau code : les inscriptions, les devoirs et les élèves suivent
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
  update public.classe_membres set code = n where code = c;
  update public.joueurs set code_classe = n where code_classe = c;
  if to_regclass('public.messages_admin') is not null then
    execute 'update public.messages_admin set cible = $1 where cible_type = ''classe'' and cible = $2' using n, c;
  end if;
  delete from public.classes_prof where code = c;
  return n;
end $$;
revoke all on function public.prof_nouveau_code(text, text) from public, anon;
grant execute on function public.prof_nouveau_code(text, text) to authenticated;

-- 7. Messages de l'admin à une classe : visibles par tous les élèves inscrits dans cette classe
do $$ begin
  if to_regclass('public.messages_admin') is not null then
    execute 'drop policy if exists "je lis mes messages" on public.messages_admin';
    execute $p$create policy "je lis mes messages" on public.messages_admin for select to authenticated using (
      expire > now() and (
        cible_type = 'tous'
        or (cible_type = 'eleve' and cible = (select auth.uid())::text)
        or (cible_type = 'classe' and cible <> '' and (
              cible = (select j.code_classe from public.joueurs j where j.id = (select auth.uid()))
              or exists (select 1 from public.classe_membres m where m.code = cible and m.joueur = (select auth.uid()))))
        or (cible_type = 'college' and cible <> '' and lower(cible) = lower((select j.college from public.joueurs j where j.id = (select auth.uid()))))
      ))$p$;
  end if;
end $$;
