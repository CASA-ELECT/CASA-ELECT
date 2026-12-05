-- ============================================================================
--  CASA-ELECT · REMISE À ZÉRO N° 1 (décembre 2026, avant le chantier de Tataouine)
--  Décisions d'Anis du 05/12/2026 (liste des 43 éléments, colonne « Proposition », avec ses précisions).
--
--  AVANT DE LANCER :
--    1. Administration → Sauvegarde → « Télécharger la sauvegarde complète » (copier le fichier sur le disque dur / le PC).
--    2. Vérifier que la sauvegarde en ligne de la nuit est verte sur GitHub.
--    3. Prévenir le personnel : ne pas utiliser l'application pendant 5 minutes.
--  ENSUITE : Supabase → SQL Editor → New query → coller tout le script → Run.
--  Le script est fait en une seule fois : s'il y a une erreur, RIEN n'est effacé.
--
--  ON GARDE : réglages (société, logo, TVA, horaires, rôles & droits, familles), articles (fiches, classement, prix,
--             quantités, prix d'achat), clients, fournisseurs, contacts administratifs, grille des tâches, ouvrages,
--             modèles d'intervention et charges fixes, personnel et comptes, fiches RH (sans les téléphones ni les retenues d'essai),
--             liste de l'outillage (remise à « Disponible »), réglages de notification, historique mensuel OpenConcerto.
--  ON EFFACE : toutes les pièces et tous les mouvements d'essai (voir la liste ci-dessous), la numérotation, la corbeille.
-- ============================================================================
begin;
set local casa.reset = 'on';   -- autorise exceptionnellement l'effacement des factures et avoirs d'essai

-- 1. Pièces, mouvements et suivis d'essai
delete from public.docs where col in (
  -- ventes
  'devis', 'cmdclients', 'livraisons', 'tickets', 'factures', 'avoirs', 'proformas', 'regroupements',
  'paiements', 'credits', 'remboursements', 'recus', 'prospects',
  -- fidélité
  'installateurs', 'points', 'formfab',
  -- achats
  'commandes', 'receptions', 'retoursfourn', 'avoirsfourn', 'facfourn', 'reglfourn',
  -- caisse et dépenses
  'caisse', 'clotures', 'depenses',
  -- stock
  'mouvements', 'sorties', 'inventaires', 'comptages', 'prixhist', 'manquees',
  -- travaux
  'dossiers', 'interventions', 'journal', 'taches', 'prepas', 'problemes', 'besoins',
  -- personnel
  'pointages', 'demandes', 'rhformations', 'rhrecrut', 'appareils', 'requests',
  -- divers
  'rdv', 'propositions', 'notifs', 'pushlog', 'counters', 'locks', 'conflicts'
);

-- 2. Fiches RH : on garde contrat, horaires, plafond d'avance, congés ; on retire les téléphones de pointage et les retenues d'essai
update public.docs set data = data - 'appareils' - 'retenues' where col = 'rh';

-- 3. Outillage : la liste reste, chaque outil revient « Disponible » au magasin, sans historique d'essai
update public.docs
   set data = (data - 'uid' - 'hist' - 'decl' - 'ctrl' - 'recuLe' - 'remisLe' - 'perte')
              || jsonb_build_object('statut', case when data->>'statut' in ('Hors service', 'À réparer') then data->>'statut' else 'Disponible' end, 'uid', '')
 where col = 'outils';

-- 4. Réglages : on retire seulement les valeurs d'essai (prévisions de trésorerie, scores des techniciens, date du dernier dossier comptable)
update public.docs set data = data - 'tresoPrev' - 'scores' - 'dossierCompta' where col = 'settings' and id = 'company';

-- 5. Corbeille : les essais effacés n'y restent pas (place libérée)
delete from public.corbeille;

commit;

-- Vérification : ce qui reste dans la base
select col as donnees, count(*) as nombre from public.docs group by col order by col;
