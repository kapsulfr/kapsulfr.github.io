-- Kapsul v2 : modération, anti-triche, mode prof, réveil
alter table public.joueurs add column if not exists masque boolean not null default false;
alter table public.joueurs add column if not exists code_classe text not null default '';
alter table public.joueurs add column if not exists minutes_sem integer not null default 0;
alter table public.joueurs add column if not exists reussite integer not null default 0;
alter table public.joueurs add column if not exists jour date not null default current_date;
alter table public.joueurs add column if not exists xp_jour integer not null default 0;

create or replace function public.kapsul_limite_xp() returns trigger
language plpgsql set search_path = ''
as '
declare gain integer;
begin
  if tg_op = ''INSERT'' then
    new.xp := least(greatest(new.xp, 0), 3000);
    new.xp_sem := least(greatest(new.xp_sem, 0), 3000);
    new.jour := current_date;
    new.xp_jour := 0;
    new.masque := false;
    return new;
  end if;
  if old.jour <> current_date then
    new.jour := current_date; new.xp_jour := 0;
  else
    new.jour := old.jour; new.xp_jour := old.xp_jour;
  end if;
  gain := new.xp - old.xp;
  if gain > 0 then
    gain := least(gain, greatest(0, 2000 - new.xp_jour));
    new.xp := old.xp + gain;
    new.xp_jour := new.xp_jour + gain;
  end if;
  new.xp_sem := least(greatest(new.xp_sem, 0), 14000);
  if current_user = ''authenticated'' then new.masque := old.masque; end if;
  return new;
end';
drop trigger if exists kapsul_limite_xp on public.joueurs;
create trigger kapsul_limite_xp before insert or update on public.joueurs
for each row execute function public.kapsul_limite_xp();

create or replace function public.admin_moderer(cible uuid, nouveau_prenom text, cacher boolean) returns void
language plpgsql security definer set search_path = ''
as '
begin
  if coalesce(auth.jwt() ->> ''email'', '''') <> ''achatlothaire@gmail.com'' then
    raise exception ''interdit'';
  end if;
  update public.joueurs
    set prenom = coalesce(nullif(trim(nouveau_prenom), ''''), prenom),
        masque = coalesce(cacher, masque)
    where id = cible;
end';
revoke all on function public.admin_moderer(uuid, text, boolean) from public, anon;
grant execute on function public.admin_moderer(uuid, text, boolean) to authenticated;

create table if not exists public.classes_prof (
  code text primary key check (code ~ '^[A-Z0-9]{6}$'),
  prof uuid not null default auth.uid() references auth.users(id) on delete cascade,
  nom text not null check (char_length(nom) between 1 and 40),
  college text not null default '' check (char_length(college) <= 60),
  created_at timestamptz not null default now()
);
alter table public.classes_prof enable row level security;
drop policy if exists "codes lisibles" on public.classes_prof;
drop policy if exists "prof cree" on public.classes_prof;
drop policy if exists "prof supprime" on public.classes_prof;
create policy "codes lisibles" on public.classes_prof for select to authenticated using (true);
create policy "prof cree" on public.classes_prof for insert to authenticated with check ((select auth.uid()) = prof);
create policy "prof supprime" on public.classes_prof for delete to authenticated using ((select auth.uid()) = prof);
grant select, insert, delete on public.classes_prof to authenticated;

create or replace function public.ping() returns integer language sql stable as 'select 1';
grant execute on function public.ping() to anon, authenticated;
