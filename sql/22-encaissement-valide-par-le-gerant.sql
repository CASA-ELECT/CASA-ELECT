-- CASA-ELECT · script 22 · remarque 382 (01/01/2027)
-- Seul le gérant valide « Encaissé », « Impayé » ou « Transaction échouée », ou revient en arrière.
-- Le dépôt à la banque (bordereau) reste possible pour le bureau. Peut être relancé sans risque.
create or replace function public.encaissement_gerant_seul() returns trigger
language plpgsql security definer set search_path = public as $$
declare a text := coalesce(new.data->>'effet', ''); b text := '';
begin
  if new.col not in ('paiements', 'recus') or auth.uid() is null or public.est_admin() then return new; end if;
  if tg_op = 'UPDATE' then b := coalesce(old.data->>'effet', ''); end if;
  if a <> b and (a in ('Encaissé', 'Impayé', 'Échouée') or b in ('Encaissé', 'Impayé', 'Échouée')) then
    raise exception 'Seul le gérant valide un encaissement.';
  end if;
  return new;
end $$;
revoke all on function public.encaissement_gerant_seul() from public, anon, authenticated;
drop trigger if exists encaissement_gerant_seul on public.docs;
create trigger encaissement_gerant_seul before insert or update on public.docs
  for each row when (new.col in ('paiements', 'recus')) execute function public.encaissement_gerant_seul();
select 'Script 22 : terminé' as resultat;
