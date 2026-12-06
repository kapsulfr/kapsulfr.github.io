-- =====================================================================
-- Kapsul v19 : cahier de textes + messages privés prof -> élève
-- A lancer APRES v18, dans Supabase > SQL Editor. Peut être relancé.
-- =====================================================================

-- 0. Fonction sûre : cet élève est-il dans cette classe ?
create or replace function public.kapsul_eleve_de(c text, e uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.classe_membres m where m.code = c and m.joueur = e)
$$;
revoke all on function public.kapsul_eleve_de(text, uuid) from public, anon;
grant execute on function public.kapsul_eleve_de(text, uuid) to authenticated;

-- 1. Cahier de textes : ce qui a été fait en classe
create table if not exists public.cahier_textes (
  id bigint generated always as identity primary key,
  code text not null references public.classes_prof(code) on delete cascade,
  prof uuid not null default auth.uid(),
  jour date not null default current_date,
  contenu text not null check (char_length(trim(contenu)) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index if not exists cahier_textes_code_jour on public.cahier_textes(code, jour desc);
alter table public.cahier_textes enable row level security;
revoke all on public.cahier_textes from anon;
grant select, insert, update, delete on public.cahier_textes to authenticated;
drop policy if exists "cahier lisible" on public.cahier_textes;
create policy "cahier lisible" on public.cahier_textes for select to authenticated
  using ((select auth.uid()) = prof or public.kapsul_membre(code) or public.est_admin());
drop policy if exists "le prof écrit" on public.cahier_textes;
create policy "le prof écrit" on public.cahier_textes for insert to authenticated
  with check ((select auth.uid()) = prof
              and exists (select 1 from public.classes_prof p where p.code = cahier_textes.code and p.prof = (select auth.uid())));
drop policy if exists "le prof modifie" on public.cahier_textes;
create policy "le prof modifie" on public.cahier_textes for update to authenticated
  using ((select auth.uid()) = prof) with check ((select auth.uid()) = prof);
drop policy if exists "le prof efface" on public.cahier_textes;
create policy "le prof efface" on public.cahier_textes for delete to authenticated
  using ((select auth.uid()) = prof);

-- 2. Messages privés : un prof écrit à UN élève de sa classe (sens unique)
create table if not exists public.messages_prof (
  id bigint generated always as identity primary key,
  code text not null references public.classes_prof(code) on delete cascade,
  prof uuid not null default auth.uid(),
  eleve uuid not null,
  texte text not null check (char_length(trim(texte)) between 1 and 1000),
  lu boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists messages_prof_eleve on public.messages_prof(eleve, created_at desc);
alter table public.messages_prof enable row level security;
revoke all on public.messages_prof from anon;
grant select, insert, update, delete on public.messages_prof to authenticated;
drop policy if exists "messages visibles" on public.messages_prof;
create policy "messages visibles" on public.messages_prof for select to authenticated
  using ((select auth.uid()) = prof or (select auth.uid()) = eleve or public.est_admin());
drop policy if exists "le prof envoie" on public.messages_prof;
create policy "le prof envoie" on public.messages_prof for insert to authenticated
  with check ((select auth.uid()) = prof
              and exists (select 1 from public.classes_prof p where p.code = messages_prof.code and p.prof = (select auth.uid()))
              and public.kapsul_eleve_de(code, eleve));
drop policy if exists "l'élève marque lu" on public.messages_prof;
create policy "l'élève marque lu" on public.messages_prof for update to authenticated
  using ((select auth.uid()) = eleve) with check ((select auth.uid()) = eleve);
drop policy if exists "le prof retire" on public.messages_prof;
create policy "le prof retire" on public.messages_prof for delete to authenticated
  using ((select auth.uid()) = prof);

-- l'élève ne peut changer QUE "lu"
create or replace function public.kapsul_msg_garde() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.code is distinct from old.code or new.prof is distinct from old.prof or new.eleve is distinct from old.eleve
     or new.texte is distinct from old.texte or new.created_at is distinct from old.created_at then
    raise exception 'Seul le statut lu peut être modifié';
  end if;
  return new;
end $$;
drop trigger if exists kapsul_msg_garde on public.messages_prof;
create trigger kapsul_msg_garde before update on public.messages_prof for each row execute function public.kapsul_msg_garde();

-- 3. Limites anti-abus
create or replace function public.kapsul_limite_prof2() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.est_admin() then return new; end if;
  if tg_table_name = 'cahier_textes' and (select count(*) from public.cahier_textes where prof = new.prof and created_at > now() - interval '1 day') >= 60 then
    raise exception 'Limite atteinte : trop d''entrées aujourd''hui';
  elsif tg_table_name = 'messages_prof' and (select count(*) from public.messages_prof where prof = new.prof and created_at > now() - interval '1 day') >= 150 then
    raise exception 'Limite atteinte : trop de messages aujourd''hui';
  end if;
  new.created_at := now();
  return new;
end $$;
drop trigger if exists kapsul_limite_prof2 on public.cahier_textes;
create trigger kapsul_limite_prof2 before insert on public.cahier_textes for each row execute function public.kapsul_limite_prof2();
drop trigger if exists kapsul_limite_prof2 on public.messages_prof;
create trigger kapsul_limite_prof2 before insert on public.messages_prof for each row execute function public.kapsul_limite_prof2();

-- Vérification (doit afficher 2 lignes)
select table_name from information_schema.tables
where table_schema = 'public' and table_name in ('cahier_textes','messages_prof') order by 1;
