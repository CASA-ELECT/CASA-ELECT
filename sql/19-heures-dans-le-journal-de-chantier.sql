-- CASA-ELECT · script 19 : heures pointées dans le journal de chantier (remarque 393, 01/01/2027)
-- Supabase → SQL Editor → New query → coller → Run. Peut être relancé. N'efface et ne modifie aucune fiche.
--   • le chef du chantier (ou son remplaçant) et le bureau voient les heures du jour de l'équipe de CE chantier seulement ;
--   • ni position, ni téléphone, ni autres jours : chaque employé garde son pointage privé.
create or replace function public.chantier_presence(p_dossier text, p_date text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d jsonb; moi text := auth.uid()::text; r jsonb;
begin
  if moi is null or not public.est_actif() then raise exception 'Cette action n''est pas autorisée avec votre profil.'; end if;
  if coalesce(p_date, '') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Date incorrecte.'; end if;
  select x.data into d from public.docs x where x.col = 'dossiers' and x.data->>'numero' = p_dossier limit 1;
  if d is null then raise exception 'Chantier introuvable.'; end if;
  if not (public.est_admin() or 'commercial' = any(public.mes_roles()) or coalesce(d->>'resp', '') = moi or exists (
    select 1 from public.docs c where c.col = 'chremp' and c.data->>'dossier' = p_dossier and c.data->>'u' = moi and coalesce(c.data->>'annule', '') <> 'true'
      and c.data->>'du' <= to_char(now() at time zone 'Africa/Tunis', 'YYYY-MM-DD') and coalesce(nullif(c.data->>'au', ''), '9999') >= to_char(now() at time zone 'Africa/Tunis', 'YYYY-MM-DD'))) then
    raise exception 'Seul le chef de ce chantier voit les heures de son équipe.'; end if;
  with e as (select distinct u from (
      select z->>'u' u from jsonb_array_elements(case when jsonb_typeof(d->'ch'->'equipe') = 'array' then d->'ch'->'equipe' else '[]'::jsonb end) z
      union all select d->>'resp'
      union all select c.data->>'u' from public.docs c where c.col = 'chremp' and c.data->>'dossier' = p_dossier and c.data->>'du' <= p_date and coalesce(nullif(c.data->>'au', ''), '9999') >= p_date) q where coalesce(u, '') <> ''),
  g as (select p.user_id::text u from public.profils p where p.role = 'admin')
  select coalesce(jsonb_object_agg(e.u, jsonb_build_object('pause', h.data->'pause',
      'e', case when j.x is null then null else jsonb_strip_nulls(jsonb_build_object('d', j.x->'d', 'f', j.x->'f', 'gaps', (select jsonb_agg(jsonb_build_object('d', k->'d', 'f', k->'f')) from jsonb_array_elements(case when jsonb_typeof(j.x->'gaps') = 'array' then j.x->'gaps' else '[]'::jsonb end) k), 'rs', j.x->'rs', 'suite', j.x->'suite')) end)), '{}'::jsonb) into r
    from e left join public.docs pt on pt.col = 'pointages' and pt.id = e.u
      left join public.docs h on h.col = 'rh' and h.id = e.u
      cross join lateral (select pt.data->'days'->p_date x) j
    where e.u not in (select g.u from g);
  return r;
end $$;
revoke all on function public.chantier_presence(text, text) from public, anon;
grant execute on function public.chantier_presence(text, text) to authenticated;

notify pgrst, 'reload schema';
-- Contrôle : le résultat doit afficher « prêt »
select 'heures dans le journal de chantier (393)' as controle, case when exists (select 1 from pg_proc where proname = 'chantier_presence') then 'prêt' else 'à relancer' end as etat;
