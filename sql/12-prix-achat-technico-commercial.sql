-- CASA-ELECT · script 12 : le technico-commercial voit et modifie les prix d'achat (remarque 207)
-- Supabase → SQL Editor → New query → coller → Run. Peut être relancé. N'efface et ne modifie aucune fiche.
insert into public.droits (role, col, niveau) values ('commercial', 'couts', 2)
on conflict (role, col) do update set niveau = 2;

select p.nom, p.role, p.roles, p.actif,
       (select count(*) from public.docs where col = 'couts') as prix_dans_la_base
from public.profils p
where 'commercial' = p.role or 'commercial' = any (coalesce(p.roles, '{}'));
