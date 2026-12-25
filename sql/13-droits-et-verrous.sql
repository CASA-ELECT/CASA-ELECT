-- CASA-ELECT · script 13 : les droits de « Rôles & droits » s'enregistrent enfin dans la base (défaut 209) + pièces verrouillées (audit, point 4)
-- Supabase → SQL Editor → New query → coller → Run. Peut être relancé. N'efface et ne modifie aucune fiche.
-- Ce script ne change encore aucun droit : ils s'activent à l'ouverture suivante de l'application par l'administrateur.

-- 1. Enregistrement des droits : Supabase refusait un « delete » sans condition
create or replace function public.droits_sync() returns trigger
language plpgsql security definer set search_path = public as $$
declare r text; v jsonb;
begin
  if new.col = 'settings' and new.id = 'droitsdb' then
    delete from public.droits where role is not null;
    for r, v in select key, value from jsonb_each(coalesce(new.data->'roles', '{}'::jsonb)) loop
      insert into public.droits (role, col, niveau)
        select r, key, least(3, greatest(0, (value)::text::int)) from jsonb_each(v)
      on conflict (role, col) do update set niveau = excluded.niveau;
    end loop;
  end if;
  return new;
end $$;

-- 2. Une fiche ne change jamais de catégorie ni de numéro (sinon une facture émise pouvait être déplacée puis supprimée)
create or replace function public.fiche_fixe() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.col is distinct from old.col or new.id is distinct from old.id then
    raise exception 'Une fiche ne peut pas changer de catégorie ni de numéro.';
  end if;
  return new;
end $$;
drop trigger if exists docs_fiche_fixe on public.docs;
create trigger docs_fiche_fixe before update on public.docs for each row execute function public.fiche_fixe();

-- 3. Contrôle : le résultat doit afficher « prêt » sur les trois lignes
select 'enregistrement des droits' as controle, case when pg_get_functiondef('public.droits_sync()'::regprocedure) like '%role is not null%' then 'prêt' else 'à refaire' end as etat
union all select 'fiches verrouillées', case when exists (select 1 from pg_trigger where tgname = 'docs_fiche_fixe') then 'prêt' else 'à refaire' end
union all select 'règles du script 10 en place', case when pg_get_functiondef('public.peut(text,text,boolean)'::regprocedure) like '%prixhist%' then 'prêt' else 'relancer le script 10' end;
