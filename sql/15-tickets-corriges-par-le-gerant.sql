-- CASA-ELECT · script 15 : un ticket est corrigé ou annulé par le gérant seulement (remarque 387, 01/01/2027)
-- Supabase → SQL Editor → New query → coller → Run. Peut être relancé. N'efface et ne modifie aucune fiche.
-- L'employé peut demander une correction ; il ne peut plus changer les lignes, le total, le client, la date ou l'état « Annulé » d'un ticket,
-- ni changer ou annuler un paiement déjà enregistré (un chèque impayé se déclare toujours).
-- Pour enlever ce blocage : drop trigger docs_ticket_gerant on public.docs;

create or replace function public.ticket_gerant() returns trigger
language plpgsql security definer set search_path = public as $$
declare o jsonb; n jsonb := new.data;
begin
  if new.col not in ('tickets', 'paiements') or auth.uid() is null or public.est_admin() then return new; end if;
  -- l'application enregistre aussi par « insertion ou mise à jour » : on compare avec la fiche déjà en base
  if tg_op = 'UPDATE' then o := old.data; else select d.data into o from public.docs d where d.col = new.col and d.id = new.id; end if;
  if o is null then
    if new.col = 'paiements' and coalesce((n->>'montant')::numeric, 0) <= 0 then raise exception 'Un paiement doit être supérieur à zéro. Seul le gérant peut corriger un paiement.'; end if;
    return new;
  end if;
  -- même numéro pris par deux postes : laissé au contrôle du script 11 (l'application prend le numéro suivant)
  if tg_op = 'INSERT' and coalesce(o->>'opId', '') <> '' and coalesce(n->>'opId', '') <> '' and n->>'opId' <> o->>'opId' then return new; end if;
  if new.col = 'tickets' then
    if (n->'lignes') is distinct from (o->'lignes') or (n->'totals') is distinct from (o->'totals') or (n->'client') is distinct from (o->'client')
       or (n->>'numero') is distinct from (o->>'numero') or (n->>'date') is distinct from (o->>'date') or (n->'by') is distinct from (o->'by')
       or (n->'modifs') is distinct from (o->'modifs') or (n->'corrHist') is distinct from (o->'corrHist')
       or ((n->>'statut') is distinct from (o->>'statut') and 'Annulé' in (coalesce(n->>'statut', ''), coalesce(o->>'statut', ''))) then
      raise exception 'Seul le gérant peut corriger ou annuler un ticket. Utilisez « Demander une correction ».';
    end if;
  elsif (n->'montant') is distinct from (o->'montant') or (n->'mode') is distinct from (o->'mode') or (n->'date') is distinct from (o->'date')
       or (n->'docId') is distinct from (o->'docId') or (n->'kind') is distinct from (o->'kind') or (n->'factureId') is distinct from (o->'factureId')
       or ((n->'annule') is distinct from (o->'annule') and not (coalesce(n->>'annule', '') = 'true' and coalesce(n->>'effet', '') = 'Impayé' and coalesce(o->>'mode', '') in ('Chèque', 'Traite'))) then
    raise exception 'Seul le gérant peut corriger un paiement déjà enregistré.';
  end if;
  return new;
end $$;
revoke execute on function public.ticket_gerant() from public, anon, authenticated;
drop trigger if exists docs_ticket_gerant on public.docs;
create trigger docs_ticket_gerant before insert or update on public.docs for each row execute function public.ticket_gerant();

-- Contrôle : le résultat doit afficher « prêt »
select 'tickets corrigés par le gérant' as controle,
       case when exists (select 1 from pg_trigger where tgname = 'docs_ticket_gerant' and tgenabled <> 'D') then 'prêt' else 'à refaire' end as etat;
