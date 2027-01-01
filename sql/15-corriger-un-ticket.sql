-- CASA-ELECT · script 15 : corriger un ticket (remarques 387 et 387 B, 01/01/2027). Remplace « 15-tickets-corriges-par-le-gerant ».
-- Supabase → SQL Editor → New query → coller → Run. Peut être relancé, même si l'ancien a déjà été lancé. N'efface et ne modifie aucune fiche.
-- Le vendeur et le technico-commercial corrigent un ticket du jour, caisse pas clôturée, APRÈS avoir prévenu le gérant ; l'ancienne version reste dans l'historique.
-- Annuler un ticket, ou corriger un jour passé : gérant seulement. Un chèque impayé se déclare toujours.
-- Pour enlever ce contrôle : drop trigger docs_ticket_gerant on public.docs;

create or replace function public.ticket_gerant() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  o jsonb; n jsonb := new.data; t jsonb; m jsonb; k int; u text := auth.uid()::text;
  auj text := to_char(now() at time zone 'Africa/Tunis', 'YYYY-MM-DD');
begin
  if new.col not in ('tickets', 'paiements') or u is null or public.est_admin() then return new; end if;
  -- l'application enregistre aussi par « insertion ou mise à jour » : on compare avec la fiche déjà en base
  if tg_op = 'UPDATE' then o := old.data; else select d.data into o from public.docs d where d.col = new.col and d.id = new.id; end if;
  if o is null then
    if new.col = 'paiements' and coalesce((n->>'montant')::numeric, 0) <= 0 then raise exception 'Un paiement doit être supérieur à zéro.'; end if;
    return new;
  end if;
  -- même numéro pris par deux postes : laissé au contrôle du script 11 (l'application prend le numéro suivant)
  if tg_op = 'INSERT' and coalesce(o->>'opId', '') <> '' and coalesce(n->>'opId', '') <> '' and n->>'opId' <> o->>'opId' then return new; end if;

  if new.col = 'tickets' then
    if (n->>'numero') is distinct from (o->>'numero') or (n->>'date') is distinct from (o->>'date') or (n->'by') is distinct from (o->'by') or (n->'corrHist') is distinct from (o->'corrHist')
       or ((n->>'statut') is distinct from (o->>'statut') and 'Annulé' in (coalesce(n->>'statut', ''), coalesce(o->>'statut', ''))) then
      raise exception 'Seul le gérant peut annuler un ticket. Utilisez « Demander l''annulation ».';
    end if;
    if (n->'lignes') is distinct from (o->'lignes') or (n->'totals') is distinct from (o->'totals') or (n->'client') is distinct from (o->'client') or (n->'modifs') is distinct from (o->'modifs') then
      if not (public.mes_roles() && array['comptoir', 'commercial']) or o->>'date' <> auj or coalesce(o->>'statut', '') <> 'À facturer' or coalesce((o->>'avoirTTC')::numeric, 0) > 0
         or exists (select 1 from public.docs d where d.col = 'clotures' and d.data->>'date' >= auj) then
        raise exception 'Ce ticket ne se corrige plus ici (jour passé, caisse clôturée ou ticket facturé). Utilisez « Demander une correction ».';
      end if;
      -- une seule ligne ajoutée à l'historique, avec l'ancienne version exacte
      k := coalesce(jsonb_array_length(o->'modifs'), 0); m := n->'modifs'->k;
      if coalesce(jsonb_array_length(n->'modifs'), 0) <> k + 1 or coalesce((n->'modifs') - k, '[]'::jsonb) <> coalesce(o->'modifs', '[]'::jsonb)
         or coalesce(m->>'by', '') <> u or coalesce(m->>'motif', '') = '' or (m->'avant'->'lignes') is distinct from (o->'lignes') or (m->'avant'->'totals') is distinct from (o->'totals') then
        raise exception 'Correction refusée : l''historique du ticket doit être gardé.';
      end if;
      if not exists (select 1 from public.docs d where d.col = 'notifs' and d.id like '%~tkc' || replace(new.id, '_', '\_') || '~%~' || u and d.modifie_le > now() - interval '12 hours') then
        raise exception 'Prévenez d''abord le gérant avec le bouton « Corriger le ticket ».';
      end if;
    end if;
    return new;
  end if;

  -- paiement déjà enregistré
  if coalesce(o->>'mode', '') in ('Chèque', 'Traite') and coalesce(n->>'annule', '') = 'true' and coalesce(n->>'effet', '') = 'Impayé'
     and (n->'montant') is not distinct from (o->'montant') and (n->'mode') is not distinct from (o->'mode') then return new; end if;
  if (n->'date') is distinct from (o->'date') or (n->'docId') is distinct from (o->'docId') or (n->'kind') is distinct from (o->'kind') or (n->'factureId') is distinct from (o->'factureId') then
    raise exception 'Seul le gérant peut corriger ce paiement.';
  end if;
  if (n->'montant') is distinct from (o->'montant') or (n->'mode') is distinct from (o->'mode') or (n->'annule') is distinct from (o->'annule') then
    select d.data into t from public.docs d where d.col = 'tickets' and d.id = o->>'docId';
    k := coalesce(jsonb_array_length(o->'corr'), 0);
    if coalesce(o->>'kind', '') <> 'tic' or t is null or o->>'date' <> auj or coalesce(o->>'annule', '') = 'true' or coalesce(t->'modifs'->-1->>'by', '') <> u
       or exists (select 1 from public.docs d where d.col = 'clotures' and d.data->>'date' >= auj)
       or coalesce(jsonb_array_length(n->'corr'), 0) <> k + 1 or coalesce(n->'corr'->k->>'by', '') <> u or (n->'corr'->k->'montant') is distinct from (o->'montant')
       or coalesce((n->>'montant')::numeric, 0) <= 0 or ((n->>'montant')::numeric > (t->'totals'->>'ttc')::numeric + 0.0005 and coalesce(n->>'annule', '') <> 'true') then
      raise exception 'Seul le gérant peut corriger ce paiement.';
    end if;
  end if;
  return new;
end $$;
revoke execute on function public.ticket_gerant() from public, anon, authenticated;
drop trigger if exists docs_ticket_gerant on public.docs;
create trigger docs_ticket_gerant before insert or update on public.docs for each row execute function public.ticket_gerant();

-- Contrôle : le résultat doit afficher « prêt »
select 'corriger un ticket (387 B)' as controle,
       case when pg_get_functiondef('public.ticket_gerant()'::regprocedure) like '%tkc%' and exists (select 1 from pg_trigger where tgname = 'docs_ticket_gerant' and tgenabled <> 'D') then 'prêt' else 'à refaire' end as etat;
