-- =====================================================================
-- Kapsul v18 : relecture de la sécurité (Méga 6)
-- A lancer APRES v17, dans Supabase > SQL Editor. Peut être relancé.
-- Avant : n'importe quel compte connecté pouvait lister TOUTES les classes
-- (nom, collège, code) et TOUS les devoirs, donc rejoindre n'importe quelle classe.
-- Après : on ne voit que ses propres classes (prof) ou celles dont on est membre (élève).
-- Pour rejoindre, l'élève doit connaître le code (fonction classe_par_code).
-- =====================================================================

-- 1. Petites fonctions "sûres" (elles évitent les boucles entre règles)
create or replace function public.kapsul_membre(c text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.classe_membres m where m.code = c and m.joueur = auth.uid())
$$;
revoke all on function public.kapsul_membre(text) from public, anon;
grant execute on function public.kapsul_membre(text) to authenticated;

create or replace function public.kapsul_classe_ouverte(c text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.classes_prof p where p.code = c and not coalesce(p.archivee, false))
$$;
revoke all on function public.kapsul_classe_ouverte(text) from public, anon;
grant execute on function public.kapsul_classe_ouverte(text) to authenticated;

-- 2. Rejoindre une classe : on ne récupère que la classe dont on tape le code
create or replace function public.classe_par_code(c text)
returns table(code text, nom text, college text, archivee boolean)
language sql stable security definer set search_path = public as $$
  select p.code, p.nom, p.college, coalesce(p.archivee, false)
  from public.classes_prof p
  where auth.uid() is not null and p.code = upper(regexp_replace(coalesce(c, ''), '[^A-Za-z0-9]', '', 'g'))
  limit 1
$$;
revoke all on function public.classe_par_code(text) from public, anon;
grant execute on function public.classe_par_code(text) to authenticated;

-- 3. Classes : visibles par leur prof, leurs élèves et l'admin
drop policy if exists "codes lisibles" on public.classes_prof;
drop policy if exists "classes visibles" on public.classes_prof;
create policy "classes visibles" on public.classes_prof for select to authenticated
  using ((select auth.uid()) = prof or public.kapsul_membre(code) or public.est_admin());

-- 4. Rejoindre : la règle passe par la fonction sûre (sinon l'élève ne "voit" pas encore la classe)
drop policy if exists "je rejoins une classe" on public.classe_membres;
create policy "je rejoins une classe" on public.classe_membres for insert to authenticated
  with check ((select auth.uid()) = joueur
              and public.kapsul_classe_ouverte(code)
              and public.kapsul_nb_classes((select auth.uid())) < 12);

-- 5. Devoirs : visibles par le prof de la classe, ses élèves et l'admin
drop policy if exists "devoirs lisibles" on public.devoirs_prof;
drop policy if exists "devoirs visibles" on public.devoirs_prof;
create policy "devoirs visibles" on public.devoirs_prof for select to authenticated
  using ((select auth.uid()) = prof or public.kapsul_membre(code) or public.est_admin());

-- 6. Rendre un devoir : seulement un devoir de sa classe
drop policy if exists "je rends" on public.devoirs_faits;
create policy "je rends" on public.devoirs_faits for insert to authenticated
  with check ((select auth.uid()) = joueur and score <= total
              and exists (select 1 from public.devoirs_prof d where d.id = devoirs_faits.devoir));

-- 7. Limites anti-abus (un compte ne peut pas remplir la base)
create or replace function public.kapsul_limite_prof() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.est_admin() then return new; end if;
  if tg_table_name = 'classes_prof' and (select count(*) from public.classes_prof where prof = new.prof) >= 30 then
    raise exception 'Limite atteinte : 30 classes maximum';
  elsif tg_table_name = 'devoirs_prof' and (select count(*) from public.devoirs_prof where prof = new.prof and created_at > now() - interval '1 day') >= 120 then
    raise exception 'Limite atteinte : trop de devoirs créés aujourd''hui';
  elsif tg_table_name = 'devoirs_modeles' and (select count(*) from public.devoirs_modeles where prof = new.prof) >= 300 then
    raise exception 'Limite atteinte : 300 devoirs dans la banque';
  end if;
  return new;
end $$;
drop trigger if exists kapsul_limite_prof on public.classes_prof;
create trigger kapsul_limite_prof before insert on public.classes_prof for each row execute function public.kapsul_limite_prof();
drop trigger if exists kapsul_limite_prof on public.devoirs_prof;
create trigger kapsul_limite_prof before insert on public.devoirs_prof for each row execute function public.kapsul_limite_prof();
drop trigger if exists kapsul_limite_prof on public.devoirs_modeles;
create trigger kapsul_limite_prof before insert on public.devoirs_modeles for each row execute function public.kapsul_limite_prof();

-- 8. Journaux du site : plafond par jour (même si quelqu'un appelle la fonction en boucle)
create or replace function public.log_erreur(p_msg text, p_page text default '', p_ver text default '', p_mobile boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_msg is null or char_length(trim(p_msg)) = 0 then return; end if;
  if (select count(*) from public.erreurs_js where created_at > now() - interval '1 minute') > 300 then return; end if;
  if (select count(*) from public.erreurs_js where jour = current_date) >= 5000 then return; end if;
  insert into public.erreurs_js(msg, page, ver, mobile)
    values (left(trim(p_msg), 300), left(coalesce(p_page,''), 40), left(coalesce(p_ver,''), 20), coalesce(p_mobile,false));
  if random() < 0.01 then delete from public.erreurs_js where jour < current_date - 60; end if;
end $$;
revoke all on function public.log_erreur(text,text,text,boolean) from public;
grant execute on function public.log_erreur(text,text,text,boolean) to anon, authenticated;

create or replace function public.log_version(p_ver text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_ver is null or p_ver !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}[a-z]{0,3}$' then return; end if;
  if not exists (select 1 from public.versions_vues where jour = current_date and ver = p_ver)
     and (select count(*) from public.versions_vues where jour = current_date) >= 40 then return; end if;
  insert into public.versions_vues(jour, ver, n) values (current_date, p_ver, 1)
    on conflict (jour, ver) do update set n = public.versions_vues.n + 1;
  if random() < 0.01 then delete from public.versions_vues where jour < current_date - 90; end if;
end $$;
revoke all on function public.log_version(text) from public;
grant execute on function public.log_version(text) to anon, authenticated;

-- Vérification (doit afficher 3 lignes)
select tablename, policyname from pg_policies
where policyname in ('classes visibles','devoirs visibles','je rejoins une classe') order by 1;
