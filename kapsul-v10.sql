-- Kapsul v10 : adresses e-mail des élèves dans le tableau de bord (lecture réservée à l'admin)
-- À lancer une seule fois dans Supabase → SQL Editor, APRÈS kapsul-v8.sql. Peut être relancé sans danger.

create or replace function public.admin_emails() returns table(id uuid, email text, confirme boolean, derniere_connexion timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.est_admin() then raise exception 'interdit'; end if;
  return query select u.id, u.email::text, (u.email_confirmed_at is not null), u.last_sign_in_at
    from auth.users u join public.joueurs j on j.id = u.id;
end $$;
revoke all on function public.admin_emails() from public, anon;
grant execute on function public.admin_emails() to authenticated;
