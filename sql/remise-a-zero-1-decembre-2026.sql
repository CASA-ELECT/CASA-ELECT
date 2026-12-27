-- ============================================================================
--  CASA-ELECT · REMISE À ZÉRO N° 1 (décembre 2026, avant le chantier de Tataouine)
--  Décisions d'Anis du 05/12/2026 (liste des 43 éléments, colonne « Proposition », avec ses précisions).
--  Version 2 du 07/12/2026 : ajoute les fiches « TEST … » (clients, fournisseurs, articles), l'outillage créé par les besoins d'essai
--  et les autorisations de crédit d'essai (remarques 98 à 108).
--
--  AVANT DE LANCER :
--    1. Administration → Sauvegarde → « Télécharger la sauvegarde complète » (copier le fichier sur le disque dur / le PC).
--    2. Vérifier que la sauvegarde en ligne de la nuit est verte sur GitHub.
--    3. Prévenir le personnel : ne pas utiliser l'application pendant 5 minutes.
--    4. Lancer d'abord seulement la requête « 0. APERÇU » ci-dessous (sélectionner ses lignes → Run) et vérifier la liste.
--  ENSUITE : Supabase → SQL Editor → New query → coller tout le script → Run.
--  Le script est fait en une seule fois : s'il y a une erreur, RIEN n'est effacé.
--
--  ON GARDE : réglages (société, logo, TVA, horaires, rôles & droits, familles), articles (fiches, classement, prix,
--             quantités, prix d'achat), clients, fournisseurs, contacts administratifs, grille des tâches, ouvrages,
--             modèles d'intervention et charges fixes, personnel et comptes, fiches RH (sans les téléphones ni les retenues d'essai),
--             liste de l'outillage (remise à « Disponible »), réglages de notification, historique mensuel OpenConcerto.
--  ON EFFACE : toutes les pièces et tous les mouvements d'essai (voir la liste ci-dessous), la numérotation, la corbeille.
-- ============================================================================
-- 0. APERÇU (ne modifie rien) : fiches « TEST … » qui seront effacées en plus des pièces
select col as donnees, id, coalesce(data->>'nom', data->>'desig', data->>'designation', data->>'ref') as nom
  from public.docs
 where col in ('clients', 'fournisseurs', 'articles')
   and upper(trim(coalesce(data->>'nom', data->>'desig', data->>'designation', ''))) like 'TEST%'
 order by col, nom;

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
  'dossiers', 'chprix', 'chcout', 'besprix', 'accords', 'chpoint', 'interventions', 'journal', 'taches', 'prepas', 'problemes', 'besoins',
  -- personnel
  'pointages', 'demandes', 'rhformations', 'rhrecrut', 'appareils', 'requests',
  -- divers
  'rdv', 'propositions', 'notifs', 'pushlog', 'counters', 'locks', 'conflicts'
);

-- 1 bis. Fiches créées pour les essais, nommées « TEST … » (clients, fournisseurs, articles)
delete from public.docs
 where col in ('clients', 'fournisseurs', 'articles', 'couts')
   and (upper(trim(coalesce(data->>'nom', data->>'desig', data->>'designation', ''))) like 'TEST%'
        or (col = 'couts' and id in (select id from public.docs a where a.col = 'articles'
              and upper(trim(coalesce(a.data->>'nom', a.data->>'desig', a.data->>'designation', ''))) like 'TEST%')));

-- 2. Fiches RH : on garde contrat, horaires, plafond d'avance, congés ; on retire les téléphones de pointage et les retenues d'essai
update public.docs set data = data - 'appareils' - 'retenues' where col = 'rh';

-- 3. Outillage : la liste reste, chaque outil revient « Disponible » au magasin, sans historique d'essai
update public.docs
   set data = (data - 'uid' - 'hist' - 'decl' - 'ctrl' - 'recuLe' - 'remisLe' - 'perte')
              || jsonb_build_object('statut', case when data->>'statut' in ('Hors service', 'À réparer') then data->>'statut' else 'Disponible' end, 'uid', '')
 where col = 'outils';
-- outils ajoutés automatiquement par les besoins d'achat d'essai (remarque 99)
delete from public.docs where col = 'outils' and id like 'otbes\_%';

-- 4. Réglages : on retire seulement les valeurs d'essai (prévisions de trésorerie, scores des techniciens, date du dernier dossier comptable)
update public.docs set data = data - 'tresoPrev' - 'scores' - 'dossierCompta' - 'creditForce' where col = 'settings' and id = 'company';

-- 5. Corbeille : les essais effacés n'y restent pas (place libérée)
delete from public.corbeille;

commit;

-- Vérification : ce qui reste dans la base
select col as donnees, count(*) as nombre from public.docs group by col order by col;
