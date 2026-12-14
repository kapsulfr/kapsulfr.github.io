-- Kapsul v20 · classement de la salle d'arcade
-- À coller dans Supabase : SQL Editor → New query → Run (une seule fois)

create table if not exists public.arcade_scores (
  joueur uuid not null default auth.uid() references auth.users(id) on delete cascade,
  jeu text not null check (jeu ~ '^[a-z0-9]{2,12}$'),
  score integer not null check (score between 0 and 1000000),
  updated_at timestamptz not null default now(),
  primary key (joueur, jeu)
);
create index if not exists arcade_scores_jeu_score on public.arcade_scores (jeu, score desc);
alter table public.arcade_scores enable row level security;

drop policy if exists "arcade visible par les connectes" on public.arcade_scores;
create policy "arcade visible par les connectes" on public.arcade_scores for select to authenticated using (true);
drop policy if exists "j'ajoute mon score" on public.arcade_scores;
create policy "j'ajoute mon score" on public.arcade_scores for insert to authenticated with check (joueur = (select auth.uid()));
drop policy if exists "je mets a jour mon score" on public.arcade_scores;
create policy "je mets a jour mon score" on public.arcade_scores for update to authenticated
  using (joueur = (select auth.uid())) with check (joueur = (select auth.uid()));
drop policy if exists "je supprime mon score ou admin" on public.arcade_scores;
create policy "je supprime mon score ou admin" on public.arcade_scores for delete to authenticated
  using (joueur = (select auth.uid()) or public.est_admin());

revoke all on public.arcade_scores from anon;
grant select, insert, update, delete on public.arcade_scores to authenticated;

-- Un record ne peut que monter, et 20 jeux maximum par élève
create or replace function public.kapsul_arcade_garde() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' then
    new.joueur := old.joueur; new.jeu := old.jeu;
    if new.score < old.score then new.score := old.score; end if;
  end if;
  if tg_op = 'INSERT' and (select count(*) from public.arcade_scores where joueur = new.joueur) >= 20 then
    raise exception 'Trop de jeux pour ce joueur';
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists kapsul_arcade_garde on public.arcade_scores;
create trigger kapsul_arcade_garde before insert or update on public.arcade_scores
  for each row execute function public.kapsul_arcade_garde();

-- Vérification : doit afficher 1 ligne
select count(*) as table_ok from information_schema.tables where table_schema = 'public' and table_name = 'arcade_scores';
