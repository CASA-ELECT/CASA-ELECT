-- CASA-ELECT · script 20 · remarque 396 (01/01/2027)
-- Écart de caisse jusqu'à 3 DT : explication facultative. À lancer après le 17, 18 et 19. Peut être relancé sans risque.

create or replace function public.caisse_compter(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  u text := auth.uid()::text; j text := p->>'date'; a jsonb; l jsonb; ok jsonb := coalesce(p->'ok', '[]'::jsonb); motif text := btrim(coalesce(p->>'motif', ''));
  auj text := to_char(now() at time zone 'Africa/Tunis', 'YYYY-MM-DD'); hier text := to_char((now() at time zone 'Africa/Tunis') - interval '1 day', 'YYYY-MM-DD');
  net numeric; rem numeric; esp numeric := (p->>'esp')::numeric; fo numeric; ec numeric; manq int; nid text; e jsonb; G jsonb;
begin
  if not public.est_magasin() then raise exception 'Cette action n''est pas autorisée avec votre profil.'; end if;
  perform pg_advisory_xact_lock(363);
  if coalesce(j, '') !~ '^\d{4}-\d{2}-\d{2}$' or j > auj then raise exception 'Date incorrecte.'; end if;
  a := public.caisse_attendue(j);
  if not public.est_admin() then
    if (a->>'deja')::int > 0 then raise exception 'Le comptage de cette journée est déjà fait. Seul le gérant peut le corriger.'; end if;
    if j < auj and not (j = hier and (now() at time zone 'Africa/Tunis')::time < time '05:30')
       and not exists (select 1 from public.docs d where d.col = 'oublisc' and d.id = u || '_' || j and d.data->>'valide' = 'true') then
      raise exception 'Le gérant doit d''abord autoriser ce comptage oublié.';
    end if;
  end if;
  fo := case when (a->>'sansFonds')::boolean then 0 else (p->>'fonds')::numeric end;
  if esp is null or fo is null or esp < 0 or fo < 0 then raise exception 'Tapez les montants comptés.'; end if;
  select coalesce(sum((x->>'m')::numeric), 0) into net from jsonb_array_elements(a->'lignes') x where x->>'t' in ('esp', 'dep', 'remb');
  rem := net + (a->>'fondsAv')::numeric - (a->>'fonds')::numeric;
  ec := round(esp + fo - net - (a->>'fondsAv')::numeric, 3);
  select count(*) into manq from jsonb_array_elements(a->'lignes') x where x->>'t' in ('tpe', 'chq') and not ok ? (x->>'id');
  if (abs(ec) > 3.0005 or manq > 0 or abs(fo - (a->>'fonds')::numeric) > 3.0005) and motif = '' then raise exception 'Écrivez l''explication de l''écart.'; end if;
  select coalesce(jsonb_agg(x || jsonb_build_object('ok', ok ? (x->>'id'))), '[]'::jsonb) into l from jsonb_array_elements(a->'lignes') x;
  select coalesce(jsonb_object_agg(t, jsonb_build_object('n', n, 'm', m)), '{}'::jsonb) into G from (
    select x->>'t' t, count(*) n, sum((x->>'m')::numeric) m from jsonb_array_elements(l) x where x->>'t' not in ('tpe', 'chq') or (x->>'ok')::boolean group by 1) q;
  nid := j || case when (a->>'deja')::int > 0 then '-' || ((a->>'deja')::int + 1)::text else '' end;
  e := jsonb_build_object('date', j, 'at', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'by', u, 'statut', 'À confirmer', 'env', coalesce((p->>'env')::boolean, false),
    'attendu', round(rem, 3), 'esp', round(esp, 3), 'fonds', a->'fonds', 'fondsAv', a->'fondsAv', 'ecart', ec, 'motif', motif, 'tot', G, 'lignes', l, 'manq', manq,
    'ids', (select coalesce(jsonb_agg(x->'id'), '[]'::jsonb) from jsonb_array_elements(l) x where x->>'t' not in ('tpe', 'chq') or (x->>'ok')::boolean))
    || case when (a->>'sansFonds')::boolean then '{}'::jsonb else jsonb_build_object('fondsC', round(fo, 3)) end;
  insert into public.docs (col, id, data) values ('enveloppes', nid, e);
  return e || jsonb_build_object('id', nid);
end $$;
revoke all on function public.caisse_compter(jsonb) from public, anon;
grant execute on function public.caisse_compter(jsonb) to authenticated;

select 'Script 20 : terminé' as resultat;
