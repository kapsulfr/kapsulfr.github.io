-- Kapsul v12 : heure limite des devoirs + quiz écrits par le prof

alter table public.devoirs_prof add column if not exists limite timestamptz;
alter table public.devoirs_prof add column if not exists questions jsonb;

alter table public.devoirs_prof drop constraint if exists devoirs_prof_type_check;
alter table public.devoirs_prof add constraint devoirs_prof_type_check
  check (type in ('cours','quiz','exos','test','diag','perso'));

alter table public.devoirs_prof drop constraint if exists devoirs_prof_questions_check;
alter table public.devoirs_prof add constraint devoirs_prof_questions_check check (
  questions is null or (
    jsonb_typeof(questions) = 'array'
    and jsonb_array_length(questions) between 1 and 20
    and octet_length(questions::text) <= 24000
  )
);

alter table public.devoirs_prof drop constraint if exists devoirs_prof_perso_check;
alter table public.devoirs_prof add constraint devoirs_prof_perso_check
  check (type <> 'perso' or questions is not null);

-- Après l'heure limite (+ 3 minutes de marge), on ne peut plus rendre le devoir
create or replace function public.kapsul_devoir_ouvert() returns trigger
language plpgsql security definer set search_path = public as $$
declare lim timestamptz;
begin
  select limite into lim from public.devoirs_prof where id = new.devoir;
  if lim is not null and now() > lim + interval '3 minutes' then
    raise exception 'Devoir fermé : heure limite dépassée';
  end if;
  return new;
end $$;
drop trigger if exists kapsul_devoir_ouvert on public.devoirs_faits;
create trigger kapsul_devoir_ouvert before insert or update on public.devoirs_faits
  for each row execute function public.kapsul_devoir_ouvert();

notify pgrst, 'reload schema';
