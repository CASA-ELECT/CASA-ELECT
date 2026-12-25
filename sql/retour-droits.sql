-- CASA-ELECT · retour en arrière : enlève les droits activés par le script 13 (on revient à la situation du 25/12 au matin)
-- À lancer seulement si un employé est bloqué dans son travail. N'efface aucune fiche.
delete from public.droits where col <> 'couts';
select count(*) as droits_restants from public.droits;
