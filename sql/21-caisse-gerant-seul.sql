-- CASA-ELECT · script 21 · remarque 404 (01/01/2027)
-- Journal de caisse : seul le gérant ajoute, change ou supprime une opération ou une clôture.
-- Les autres profils gardent la lecture donnée dans Rôles & droits. Le comptage du soir, les versements
-- demandés et les remboursements passent par leurs propres fonctions et ne changent pas.
-- Peut être relancé sans risque.
drop policy if exists "docs : caisse, gérant seul, ajouter" on public.docs;
create policy "docs : caisse, gérant seul, ajouter" on public.docs as restrictive for insert to authenticated
  with check (col not in ('caisse', 'clotures') or public.est_admin());
drop policy if exists "docs : caisse, gérant seul, modifier" on public.docs;
create policy "docs : caisse, gérant seul, modifier" on public.docs as restrictive for update to authenticated
  using (col not in ('caisse', 'clotures') or public.est_admin())
  with check (col not in ('caisse', 'clotures') or public.est_admin());
drop policy if exists "docs : caisse, gérant seul, effacer" on public.docs;
create policy "docs : caisse, gérant seul, effacer" on public.docs as restrictive for delete to authenticated
  using (col not in ('caisse', 'clotures') or public.est_admin());
select 'Script 21 : terminé' as resultat;
