-- ============================================================================
--  CASA-ELECT · script 10 : corrections de l'audit du 05/12/2026
--  À lancer une fois dans Supabase → SQL Editor → New query → Run (après les scripts 1 à 9).
--  Peut être relancé sans risque. Ne supprime aucune donnée et ne remplit pas la base.
--
--  P2  index : la vérification « vente déjà enregistrée ? » ne parcourt plus tous les tickets
--  S1  tickets, paiements, reçus, interventions… : plus de suppression par un employé (administrateur seulement)
--  S5  une facture ou un avoir émis ne peut plus repasser en « Brouillon »
--  S2  règles pour les données qui n'en avaient pas (notifications, téléphones de pointage, abonnements…)
--  S3  historique des prix réservé à ceux qui voient les prix d'achat
--  S6  grille des tâches, modèles et ouvrages : modifiables par l'administrateur et le technico-commercial seulement
-- ============================================================================

-- P2 : index sur le numéro d'opération (protection contre le double clic)
create index if not exists docs_opid_idx on public.docs (col, (data->>'opId'));
-- La recherche passe par cette fonction : l'index est utilisé, puis le droit de lecture est vérifié sur la seule pièce trouvée
-- (une recherche directe vérifiait le droit sur chacune des 30 000 pièces avant de regarder l'index).
create or replace function public.doc_par_op(p_col text, p_op text) returns table (id text, data jsonb)
language plpgsql stable security definer set search_path = public as $$
declare r record;
begin
  if coalesce(p_op, '') = '' then return; end if;
  for r in select d.id, d.data from public.docs d where d.col = p_col and d.data->>'opId' = p_op limit 5 loop
    if public.peut(p_col, r.id, false) then id := r.id; data := r.data; return next; return; end if;
  end loop;
end $$;
revoke all on function public.doc_par_op(text, text) from public, anon;
grant execute on function public.doc_par_op(text, text) to authenticated;

-- S1, S2, S3, S6 : droits
create or replace function public.peut(p_col text, p_id text, p_ecrire boolean) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c text := split_part(p_col, '/', 1); r public.regles%rowtype; u text := auth.uid()::text;
begin
  if c = 'requests' and p_id = u and u is not null then return true; end if;
  if not public.est_actif() then return false; end if;
  if public.est_admin() then return true; end if;
  -- notifications : seulement le destinataire (1re partie de l'identifiant) ou l'auteur (4e partie)
  if c = 'notifs' then return split_part(p_id, '~', 1) = u or split_part(p_id, '~', 4) = u; end if;
  -- données personnelles d'un appareil : seulement les siennes (identifiant qui commence par son numéro)
  if c in ('pushsubs', 'appareils') then return p_id = u or p_id like u || '\_%'; end if;
  if c = 'agprefs' then return (not p_ecrire) or p_id = u; end if;
  -- historique des prix : lecture réservée à ceux qui voient les prix d'achat
  if c = 'prixhist' and p_id like 'pa\_%' then return public.niveau('couts') >= 1; end if;
  -- grille des tâches, modèles, ouvrages : écriture par le technico-commercial seulement (et l'administrateur)
  if c in ('services', 'modeles', 'ouvrages') and p_ecrire and not ('commercial' = any (public.mes_roles())) then return false; end if;
  select * into r from public.regles where col = c;
  if found and p_id = u and (case when p_ecrire then r.soi_ecrire else r.soi_lire end) then return true; end if;
  if exists (select 1 from public.droits where col = c) then
    return public.niveau(c) >= (case when p_ecrire then 2 else 1 end);
  end if;
  if found then return (case when p_ecrire then r.ecrire else r.lire end) = 'tous'; end if;
  return true;  -- collections techniques (verrous, conflits…)
end $$;

create or replace function public.peut_effacer(p_col text, p_id text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c text := split_part(p_col, '/', 1);
begin
  if not public.est_actif() then return false; end if;
  if public.est_admin() then return true; end if;
  if c = 'notifs' then return split_part(p_id, '~', 1) = auth.uid()::text; end if;
  -- pièces et traces : jamais supprimées par un employé (annulation tracée dans l'application)
  if c in ('tickets', 'paiements', 'recus', 'credits', 'remboursements', 'livraisons', 'interventions', 'dossiers',
           'prepas', 'outils', 'mouvements', 'prixhist', 'counters', 'appareils', 'pointages', 'points', 'journal',
           'historique', 'proformas', 'pushlog') then return false; end if;
  if exists (select 1 from public.droits where col = c) then return public.niveau(c) >= 3 and public.peut(p_col, p_id, true); end if;
  return public.peut(p_col, p_id, true);
end $$;

-- S5 : verrou des factures renforcé (une pièce émise ne repasse pas en Brouillon)
create or replace function public.verrou_factures() returns trigger
language plpgsql as $$
begin
  if coalesce(current_setting('casa.reset', true), '') = 'on' then
    if tg_op = 'DELETE' then return old; end if; return new;
  end if;
  if tg_op = 'DELETE' then
    if old.col in ('factures', 'avoirs') then raise exception 'Une facture ou un avoir émis ne peut pas être supprimé : faites un avoir.'; end if;
    return old;
  end if;
  if new.col in ('factures', 'avoirs') and coalesce(old.data->>'statut', '') <> 'Brouillon' then
    if coalesce(new.data->>'statut', '') = 'Brouillon' then
      raise exception 'Facture émise : elle ne peut pas redevenir un brouillon. Corrigez-la par un avoir.';
    end if;
    if (new.data->'lignes') is distinct from (old.data->'lignes') or (new.data->'totals') is distinct from (old.data->'totals')
       or (new.data->>'numero') is distinct from (old.data->>'numero') or (new.data->>'type') is distinct from (old.data->>'type')
       or (new.data->>'date') is distinct from (old.data->>'date') or (new.data->'client') is distinct from (old.data->'client') then
      raise exception 'Facture émise : elle ne peut plus être modifiée. Corrigez-la par un avoir.';
    end if;
  end if;
  return new;
end $$;

-- S3 : les lignes « prix d'achat » de l'historique des prix sont rangées à part (identifiant pa_…)
--     (copie sous le nouvel identifiant puis retrait de l'ancien, pour que les appareils se mettent à jour)
insert into public.docs (col, id, data)
  select col, 'pa_' || id, data from public.docs
   where col = 'prixhist' and data->>'champ' like 'Prix d''achat%' and id not like 'pa\_%'
  on conflict (col, id) do nothing;
delete from public.docs
 where col = 'prixhist' and data->>'champ' like 'Prix d''achat%' and id not like 'pa\_%';

notify pgrst, 'reload schema';  -- l'API voit tout de suite la nouvelle fonction

select 'script 10 installé' as resultat,
       (select count(*) from pg_indexes where indexname = 'docs_opid_idx') as index_opid;
