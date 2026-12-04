-- ============================================================================
--  CASA-ELECT · script 8 : espace utilisé, nettoyage et archives (remarque 91)
--  À lancer une fois dans Supabase → SQL Editor (après les scripts 1 à 7).
--  1. taille_base()      : taille réelle de la base et par type de données (administrateur seulement)
--  2. vider_corbeille()  : retire définitivement de la corbeille des éléments déjà sauvegardés
--                          dans un fichier (administrateur seulement, appelé après sa confirmation)
--  Rien n'est effacé par ce script lui-même.
-- ============================================================================

create or replace function public.taille_base() returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  if not public.est_admin() then return null; end if;
  select jsonb_build_object(
    'base', pg_database_size(current_database()),
    'docs', pg_total_relation_size('public.docs'),
    'corbeille', pg_total_relation_size('public.corbeille'),
    'par_col', coalesce((select jsonb_object_agg(col, jsonb_build_object('n', n, 'octets', o))
                         from (select col, count(*) n, sum(pg_column_size(data)) o from public.docs group by col) x), '{}'::jsonb),
    'corbeille_n', (select count(*) from public.corbeille),
    'corbeille_vieux', (select jsonb_build_object('n', count(*), 'octets', coalesce(sum(pg_column_size(data)), 0))
                        from public.corbeille where supprime_le < now() - interval '6 months')
  ) into r;
  return r;
end $$;
revoke all on function public.taille_base() from public, anon;
grant execute on function public.taille_base() to authenticated;

-- p_avant : retire les éléments supprimés avant cette date ; p_ids : ou seulement ces éléments ("col/id")
create or replace function public.vider_corbeille(p_avant timestamptz default null, p_ids jsonb default null) returns integer
language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if not public.est_admin() then raise exception 'Réservé à l''administrateur.'; end if;
  if p_ids is not null then
    delete from public.corbeille c where (c.col || '/' || c.id) in (select jsonb_array_elements_text(p_ids));
  elsif p_avant is not null then
    delete from public.corbeille c where c.supprime_le < p_avant;
  else
    raise exception 'Indiquez une date ou une liste.';
  end if;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.vider_corbeille(timestamptz, jsonb) from public, anon;
grant execute on function public.vider_corbeille(timestamptz, jsonb) to authenticated;

-- Vérification : doit afficher la taille de la base (connecté en administrateur dans l'application,
-- ou ici une ligne non nulle seulement si vous êtes administrateur)
select 'script 8 installé' as etat;
