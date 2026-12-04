-- Kapsul v11 : nombre de sorties de page pendant un devoir
alter table public.devoirs_faits add column if not exists sorties smallint not null default 0;
alter table public.devoirs_faits drop constraint if exists devoirs_faits_sorties_check;
alter table public.devoirs_faits add constraint devoirs_faits_sorties_check check (sorties between 0 and 999);
notify pgrst, 'reload schema';

-- Le nombre de sorties ne peut jamais baisser (même en refaisant le devoir)
create or replace function public.kapsul_sorties_garde() returns trigger
language plpgsql set search_path = public as $$
begin
  new.sorties := greatest(coalesce(new.sorties, 0), coalesce(old.sorties, 0));
  return new;
end $$;
drop trigger if exists kapsul_sorties_garde on public.devoirs_faits;
create trigger kapsul_sorties_garde before update on public.devoirs_faits
  for each row execute function public.kapsul_sorties_garde();
notify pgrst, 'reload schema';
