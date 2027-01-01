-- CASA-ELECT · script 17 : ventes et travaux dans la caisse du magasin, enveloppes et bons (remarque 392, 01/01/2027)
-- Supabase → SQL Editor → New query → coller → Run (après le script 16). Peut être relancé. N'efface et ne modifie aucune fiche.
--   • chaque ligne du comptage dit si l'argent vient des ventes du magasin ou des travaux ;
--   • l'argent d'une enveloppe versé à la banque ou utilisé pour une dépense est remplacé par un bon : le total de l'enveloppe ne change jamais ;
--   • un versement est demandé par le gérant seulement ; le magasin l'exécute et tape le n° du bordereau.

-- 1. Ventes (M) ou travaux (T), d'après la pièce payée
create or replace function public.piece_part(x jsonb) returns text language sql immutable as $$
  select case when x is null then 'M' when x->>'part' in ('M', 'T') then x->>'part'
    when coalesce(x->>'dossier', '') <> '' or coalesce(x->>'interventionId', '') <> '' or x->>'activite' = 'Travaux' then 'T'
    when x->>'activite' = 'Comptoir' or x->>'type' in ('FC', 'TC') then 'M' when x->>'type' = 'FT' then 'T' else 'M' end
$$;

-- 2. Argent et pièces pas encore comptés : comme avant, avec l'origine en plus
drop function if exists public.caisse_lignes(text);
create or replace function public.caisse_lignes(p_date text) returns table (id text, t text, m numeric, num text, cl text, piece text, jour text, vt text, md text)
language plpgsql stable security definer set search_path = public as $$
declare dep text; lim timestamptz; depuis date;
begin
  select d.data->'passation'->>'depuis' into dep from public.docs d where d.col = 'settings' and d.id = 'company';
  if coalesce(dep, '') = '' then return; end if;
  depuis := greatest(dep::date, p_date::date - 60); lim := depuis::timestamp at time zone 'Africa/Tunis' - interval '1 day';
  return query
  with adm as (select p.user_id::text u from public.profils p where p.role = 'admin'),
  env as (select d.data from public.docs d where d.col = 'enveloppes' and d.data->>'date' >= depuis::text),
  vus as (select jsonb_array_elements_text(e.data->'ids') i from env e),
  jours as (select distinct e.data->>'date' j from env e),
  X as (
    -- ventes et paiements des clients
    select 'p:' || p.id i, case p.data->>'mode' when 'Espèces' then 'esp' when 'Carte' then 'tpe' when 'Carte bancaire' then 'tpe' when 'Chèque' then 'chq' when 'Traite' then 'chq' when 'Virement' then 'vir' end k,
      (p.data->>'montant')::numeric mt, p.data->>'numero' nu, coalesce(x.data->'client'->>'nom', '') c, concat_ws(' · ', nullif(p.data->>'piece', ''), nullif(p.data->>'banque', ''), nullif(p.data->>'echeance', '')) pc, coalesce(p.data->>'at', p.data->>'date' || 'T12:00:00Z') le,
      coalesce(nullif(p.data->>'part', ''), public.piece_part(x.data)) v, p.data->>'mode' md
    from public.docs p left join public.docs x on x.col = case when p.data->>'kind' = 'tic' then 'tickets' else 'factures' end and x.id = coalesce(p.data->>'docId', p.data->>'factureId')
    where p.col = 'paiements' and p.modifie_le >= lim and coalesce(p.data->>'annule', '') <> 'true'
      and case when p.data ? 'tiroir' then p.data->>'tiroir' = 'true'
               when coalesce(p.data->>'corrDe', '') <> '' and p.data->>'by' in (select u from adm) then false
               else p.data->>'kind' = 'tic' or x.data->>'source' = 'comptoir' or not (coalesce(p.data->>'by', '') in (select u from adm)) end
    union all
    -- reçus encaissés par le bureau, et argent d'un technicien remis au bureau
    select 'r:' || r.id, case r.data->>'mode' when 'Espèces' then 'esp' when 'Carte bancaire' then 'tpe' when 'Carte' then 'tpe' when 'Chèque' then 'chq' when 'Traite' then 'chq' when 'Virement' then 'vir' end,
      (r.data->>'montant')::numeric, r.data->>'numero', coalesce(r.data->'client'->>'nom', ''), concat_ws(' · ', nullif(r.data->>'cheque', ''), nullif(r.data->'chq'->>'num', ''), nullif(r.data->>'banque', '')),
      case when r.data->>'source' = 'interv' then r.data->>'reverseLe' else coalesce(r.data->>'at', r.data->>'date' || 'T12:00:00Z') end, coalesce(nullif(r.data->>'part', ''), 'T'), r.data->>'mode'
    from public.docs r where r.col = 'recus' and r.modifie_le >= lim and coalesce(r.data->>'statut', '') !~ '^Annul'
      and case when r.data->>'source' = 'interv' then r.data->>'reverse' = 'true' and not (coalesce(r.data->>'reversePar', '') in (select u from adm)) else not (coalesce(r.data->>'by', '') in (select u from adm)) end
    union all
    select 'b:' || b.id, 'remb', -(b.data->>'montant')::numeric, b.data->>'avoir', coalesce(b.data->>'client', ''), '', coalesce(b.data->>'at', b.data->>'date' || 'T12:00:00Z'),
      (select public.piece_part(f.data) from public.docs v join public.docs f on f.col = 'factures' and f.id = v.data->>'factureId' where v.col = 'avoirs' and v.data->>'numero' = b.data->>'avoir' limit 1), 'Espèces'
    from public.docs b where b.col = 'remboursements' and b.modifie_le >= lim and b.data->>'mode' = 'Espèces' and not (coalesce(b.data->>'by', '') in (select u from adm))
    union all
    select 'd:' || d.id, 'dep', -(d.data->>'montant')::numeric, d.data->>'libelle', '', '', coalesce(d.data->>'at', d.data->>'date' || 'T12:00:00Z'),
      case when coalesce(d.data->>'dossier', '') <> '' or d.data->>'activite' = 'Travaux' then 'T' else 'M' end, 'Espèces'
    from public.docs d where d.col = 'depenses' and d.modifie_le >= lim and d.data->>'tiroir' = 'true' and d.data->>'mode' = 'Espèces' and coalesce(d.data->>'statut', '') <> 'À confirmer'
  ), Y as (select X.*, to_char((X.le)::timestamptz at time zone 'Africa/Tunis', 'YYYY-MM-DD') j from X where X.k is not null and X.le is not null)
  select Y.i, Y.k, Y.mt, coalesce(Y.nu, ''), Y.c, coalesce(Y.pc, ''), Y.j, coalesce(Y.v, 'M'), coalesce(Y.md, '') from Y
  where Y.i not in (select v.i from vus v where v.i is not null) and Y.j >= depuis::text
    -- la journée demandée, et ce qui restait d'une journée déjà comptée ; une journée oubliée se compte à part
    and (p_date = 'tout' or Y.j = p_date or (Y.j < p_date and Y.j in (select jj.j from jours jj)))
  order by Y.j, Y.i;
end $$;
revoke all on function public.caisse_lignes(text) from public, anon, authenticated;

create or replace function public.caisse_attendue(p_date text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s jsonb; f numeric; fa numeric; r jsonb; apres boolean; nb int;
begin
  if not public.est_magasin() then raise exception 'Cette action n''est pas autorisée avec votre profil.'; end if;
  select d.data->'passation' into s from public.docs d where d.col = 'settings' and d.id = 'company';
  f := coalesce((s->>'fonds')::numeric, 60);
  select (d.data->>'fondsC')::numeric into fa from public.docs d where d.col = 'enveloppes' and d.data ? 'fondsC' and d.data->>'date' >= coalesce(s->>'depuis', '') order by d.data->>'at' desc limit 1;
  select exists (select 1 from public.docs d where d.col = 'enveloppes' and d.data->>'date' > p_date), (select count(*) from public.docs d where d.col = 'enveloppes' and d.data->>'date' = p_date) into apres, nb;
  select coalesce(jsonb_agg(to_jsonb(l)), '[]'::jsonb) into r from public.caisse_lignes(p_date) l;
  -- journée oubliée comptée après coup : le fonds de caisse a déjà été compté
  return jsonb_build_object('date', p_date, 'fonds', case when apres then 0 else f end, 'fondsAv', case when apres then 0 else coalesce(fa, (s->>'fonds0')::numeric, f) end, 'sansFonds', apres, 'deja', nb, 'lignes', r);
end $$;
revoke all on function public.caisse_attendue(text) from public, anon;
grant execute on function public.caisse_attendue(text) to authenticated;

-- 3. Enregistrer le comptage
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
  if (abs(ec) > 0.0005 or manq > 0 or abs(fo - (a->>'fonds')::numeric) > 0.0005) and motif = '' then raise exception 'Écrivez l''explication de l''écart.'; end if;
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

-- 4. Prendre l'argent dans les enveloppes, la plus ancienne d'abord ; un bon prend sa place
create or replace function public.caisse_prelever(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d jsonb; e record; r numeric; v numeric; reste numeric; L jsonb := '[]'::jsonb; dispo numeric; now_ text := to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  if not public.est_magasin() then raise exception 'Cette action n''est pas autorisée avec votre profil.'; end if;
  perform pg_advisory_xact_lock(363);
  select x.data into d from public.docs x where x.col = 'depdem' and x.id = p_id for update;
  if d is null then raise exception 'Demande introuvable.'; end if;
  if jsonb_array_length(coalesce(d->'prel', '[]'::jsonb)) > 0 then return d; end if;
  if d->>'k' = 'vers' then if d->>'statut' <> 'À verser' then raise exception 'Cette demande est déjà traitée.'; end if;
  elsif not public.est_admin() then raise exception 'Seul le gérant confirme une dépense.';
  elsif d->>'statut' <> 'Demandée' then raise exception 'Cette demande est déjà traitée.'; end if;
  r := round((d->>'montant')::numeric, 3);
  if r is null or r <= 0 then raise exception 'Montant incorrect.'; end if;
  select coalesce(sum((x.data->>'esp')::numeric - coalesce((select sum((b->>'m')::numeric) from jsonb_array_elements(x.data->'bons') b), 0)), 0) into dispo
    from public.docs x where x.col = 'enveloppes' and x.data->>'statut' = 'À confirmer';
  if dispo < r then raise exception 'Les enveloppes contiennent seulement % DT en espèces.', replace(to_char(dispo, 'FM999990.000'), '.', ','); end if;
  for e in select x.id, x.data from public.docs x where x.col = 'enveloppes' and x.data->>'statut' = 'À confirmer' order by x.data->>'date', x.data->>'at' for update loop
    exit when r <= 0;
    reste := (e.data->>'esp')::numeric - coalesce((select sum((b->>'m')::numeric) from jsonb_array_elements(e.data->'bons') b), 0);
    continue when reste <= 0;
    v := least(reste, r); r := r - v;
    update public.docs set data = data || jsonb_build_object('bons', coalesce(data->'bons', '[]'::jsonb) || jsonb_build_object('id', p_id, 'k', coalesce(d->>'k', 'dep'), 'm', v, 'reste', reste - v, 'lib', coalesce(d->>'libelle', ''), 'at', now_)) where col = 'enveloppes' and id = e.id;
    L := L || jsonb_build_object('env', e.id, 'date', e.data->>'date', 'm', v, 'reste', reste - v);
  end loop;
  d := d || jsonb_build_object('prel', L, 'prelLe', now_, 'prelPar', auth.uid()::text) || case when d->>'k' = 'vers' then jsonb_build_object('statut', 'En route') else '{}'::jsonb end;
  update public.docs set data = d where col = 'depdem' and id = p_id;
  return d;
end $$;
revoke all on function public.caisse_prelever(text) from public, anon;
grant execute on function public.caisse_prelever(text) to authenticated;

-- argent déposé : n° du bordereau, puis l'argent passe de la caisse à la banque (une seule fois)
create or replace function public.caisse_verser(p_id text, p_ref text, p_date text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d jsonb; ref text := btrim(coalesce(p_ref, '')); auj date := (now() at time zone 'Africa/Tunis')::date; clo text; jr text; now_ text := to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  if not public.est_magasin() then raise exception 'Cette action n''est pas autorisée avec votre profil.'; end if;
  perform pg_advisory_xact_lock(363);
  select x.data into d from public.docs x where x.col = 'depdem' and x.id = p_id and x.data->>'k' = 'vers' for update;
  if d is null then raise exception 'Demande introuvable.'; end if;
  if d->>'statut' <> 'En route' then raise exception 'Ce versement est déjà enregistré ou annulé.'; end if;
  if ref = '' then raise exception 'Tapez le n° du bordereau.'; end if;
  if coalesce(p_date, '') !~ '^\d{4}-\d{2}-\d{2}$' or p_date::date > auj or p_date::date < auj - 31 then raise exception 'Date incorrecte.'; end if;
  if exists (select 1 from public.docs c where c.col = 'caisse' and c.data->>'type' = 'Versement banque' and lower(btrim(coalesce(c.data->>'ref', ''))) = lower(ref) and coalesce(c.data->>'compte', '') = coalesce(d->>'compte', '')) then
    raise exception 'Le bordereau n° % est déjà enregistré pour ce compte.', ref; end if;
  select max(c.data->>'date') into clo from public.docs c where c.col = 'clotures';
  jr := case when clo is not null and p_date <= clo then to_char(clo::date + 1, 'YYYY-MM-DD') else p_date end;
  insert into public.docs (col, id, data) values ('caisse', 'vers_' || p_id, jsonb_build_object('type', 'Versement banque', 'date', jr, 'montant', (d->>'montant')::numeric, 'ref', ref, 'compte', coalesce(d->>'compte', ''),
    'note', 'Argent des enveloppes' || case when jr <> p_date then ', déposé le ' || to_char(p_date::date, 'DD/MM/YYYY') else '' end, 'demande', p_id, 'by', auth.uid()::text, 'at', now_));
  update public.docs e set data = jsonb_set(e.data, '{bons}', (select jsonb_agg(case when b->>'id' = p_id then b || jsonb_build_object('ref', ref, 'date', p_date) else b end) from jsonb_array_elements(e.data->'bons') b))
    where e.col = 'enveloppes' and e.data->'bons' @> jsonb_build_array(jsonb_build_object('id', p_id));
  d := d || jsonb_build_object('statut', 'Versée', 'ref', ref, 'dateV', p_date, 'verseLe', now_, 'versePar', auth.uid()::text);
  update public.docs set data = d where col = 'depdem' and id = p_id;
  return d;
end $$;
revoke all on function public.caisse_verser(text, text, text) from public, anon;
grant execute on function public.caisse_verser(text, text, text) to authenticated;

-- gérant : annuler un versement pas encore déposé ; l'argent est remis dans ses enveloppes
create or replace function public.caisse_annuler_versement(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d jsonb;
begin
  if not public.est_admin() then raise exception 'Seul le gérant annule un versement.'; end if;
  perform pg_advisory_xact_lock(363);
  select x.data into d from public.docs x where x.col = 'depdem' and x.id = p_id and x.data->>'k' = 'vers' for update;
  if d is null or d->>'statut' not in ('À verser', 'En route') then raise exception 'Ce versement est déjà enregistré ou annulé.'; end if;
  update public.docs e set data = jsonb_set(e.data, '{bons}', coalesce((select jsonb_agg(b) from jsonb_array_elements(e.data->'bons') b where b->>'id' <> p_id), '[]'::jsonb))
    where e.col = 'enveloppes' and e.data->'bons' @> jsonb_build_array(jsonb_build_object('id', p_id));
  d := (d - 'prel') || jsonb_build_object('statut', 'Annulée', 'decLe', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'decPar', auth.uid()::text);
  update public.docs set data = d where col = 'depdem' and id = p_id;
  return d;
end $$;
revoke all on function public.caisse_annuler_versement(text) from public, anon;
grant execute on function public.caisse_annuler_versement(text) to authenticated;

notify pgrst, 'reload schema';
-- Contrôle : le résultat doit afficher « prêt »
select 'ventes, travaux et enveloppes (392)' as controle,
       case when exists (select 1 from pg_proc where proname = 'caisse_verser') and exists (select 1 from pg_proc where proname = 'piece_part') and exists (select 1 from pg_proc where proname = 'caisse_attendue') then 'prêt' else 'lancer d''abord le script 16' end as etat;
