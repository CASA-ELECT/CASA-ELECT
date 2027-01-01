-- CASA-ELECT · script 18 : « J'ai payé », remboursements et argent confié au chef de chantier (remarque 392, étape B, 01/01/2027)
-- Supabase → SQL Editor → New query → coller → Run (après les scripts 16 et 17). Peut être relancé. N'efface et ne modifie aucune fiche.
--   • une somme payée de sa poche est confirmée par le gérant, ou par le bureau pour un technicien ; jamais par soi-même (sauf le gérant) ;
--   • un remboursement est un mouvement de caisse, fait une seule fois, compté le soir ; ce n'est jamais une deuxième dépense ;
--   • l'argent confié n'est visible que par le gérant et la personne qui le porte.

-- 1. Argent confié : écriture par le gérant ; chacun lit le sien
insert into public.regles (col, lire, ecrire, soi_lire, soi_ecrire) values ('confies', 'admin', 'admin', false, false)
on conflict (col) do update set lire = excluded.lire, ecrire = excluded.ecrire, soi_lire = excluded.soi_lire, soi_ecrire = excluded.soi_ecrire;
drop policy if exists "docs : mon argent confié" on public.docs;
create policy "docs : mon argent confié" on public.docs for select to authenticated using (
  col = 'confies' and data->>'who' = (select auth.uid())::text and (select public.est_actif()));

-- 2. Comptage du soir : comme avant, avec les remboursements en plus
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
    union all
    -- employés remboursés avec la caisse (script 18)
    select 'rb:' || d.id || ':' || z.v, 'dep', -z.m, 'Remboursement ' || coalesce(d.data->>'nom', ''), '', '', d.data->>'at', z.v, 'Espèces'
    from public.docs d cross join lateral (values ('M', coalesce((d.data->>'pM')::numeric, 0)), ('T', coalesce((d.data->>'pT')::numeric, 0))) z(v, m)
    where d.col = 'depdem' and d.modifie_le >= lim and d.data->>'k' = 'remb' and d.data->>'statut' = 'Remboursé' and d.data->>'src' = 'caisse' and z.m > 0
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

-- 3. Confirmer ou refuser une somme payée de sa poche
create or replace function public.jp_decider(p_id text, p_ok boolean, p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d jsonb; moi text := auth.uid()::text; now_ text := to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'); qui text; m numeric; pt text;
begin
  if not public.est_actif() or not (public.est_admin() or 'commercial' = any(public.mes_roles())) then raise exception 'Cette action n''est pas autorisée avec votre profil.'; end if;
  perform pg_advisory_xact_lock(363);
  select x.data into d from public.docs x where x.col = 'besoins' and x.id = p_id and x.data->>'jp' = 'true' for update;
  if d is null then raise exception 'Demande introuvable.'; end if;
  qui := d->>'by';
  if not public.est_admin() and (qui = moi or not exists (select 1 from public.profils p where p.user_id::text = qui and p.role = 'technicien')) then raise exception 'Seul le gérant confirme cette somme.'; end if;
  if coalesce(d->>'jpSt', 'Envoyée') <> 'Envoyée' then raise exception 'Cette somme est déjà traitée.'; end if;
  m := round((d->>'jpM')::numeric, 3);
  if m is null or m <= 0 then raise exception 'Montant incorrect.'; end if;
  pt := case when coalesce(d->>'dossier', '') <> '' or coalesce(d->>'interventionId', '') <> '' then 'T' when d->>'jpP' = 'T' then 'T' else 'M' end;
  if p_ok then
    insert into public.docs (col, id, data) values ('depdem', 'rb_' || p_id, jsonb_build_object('k', 'rb', 'statut', 'À rembourser', 'who', qui, 'montant', m, 'part', pt, 'lib', coalesce(nullif(d->'lignes'->0->>'desig', ''), 'J''ai payé'), 'besoinId', p_id, 'jp', true, 'date', d->>'date', 'by', moi, 'at', now_));
    d := d || jsonb_build_object('jpSt', 'Confirmée', 'jpPar', moi, 'jpLe', now_);
  else
    d := d || jsonb_build_object('jpSt', 'Refusée', 'jpPar', moi, 'jpLe', now_, 'jpNote', left(coalesce(p_note, ''), 200), 'statut', 'Annulée',
      'lignes', (select jsonb_agg(l || '{"st": "Annulée"}'::jsonb) from jsonb_array_elements(d->'lignes') l));
  end if;
  update public.docs set data = d where col = 'besoins' and id = p_id;
  return d;
end $$;
revoke all on function public.jp_decider(text, boolean, text) from public, anon;
grant execute on function public.jp_decider(text, boolean, text) to authenticated;

-- 4. Rembourser une personne : une seule sortie d'argent pour tout ce qui est confirmé
create or replace function public.caisse_rembourser(p_who text, p_ids jsonb, p_src text, p_nom text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e record; n int := 0; pm numeric := 0; pt numeric := 0; moi text := auth.uid()::text; now_ text := to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'); jr text := to_char(now() at time zone 'Africa/Tunis', 'YYYY-MM-DD'); clo text; r jsonb; rid text := 'rm_' || replace(gen_random_uuid()::text, '-', '');
begin
  if not public.est_magasin() then raise exception 'Cette action n''est pas autorisée avec votre profil.'; end if;
  if p_src not in ('caisse', 'gerant') or (p_src = 'gerant' and not public.est_admin()) then raise exception 'Choix incorrect.'; end if;
  perform pg_advisory_xact_lock(363);
  for e in select x.id, x.data from public.docs x where x.col = 'depdem' and x.data->>'k' = 'rb' and x.data->>'who' = p_who and p_ids ? x.id for update loop
    if e.data->>'statut' <> 'À rembourser' then raise exception 'Une partie est déjà remboursée : rouvrez la liste.'; end if;
    n := n + 1;
    if e.data->>'part' = 'T' then pt := pt + (e.data->>'montant')::numeric; else pm := pm + (e.data->>'montant')::numeric; end if;
    update public.docs set data = data || jsonb_build_object('statut', 'Remboursée', 'remb', rid, 'rembLe', jr) where col = 'depdem' and id = e.id;
    if e.data->>'jp' = 'true' then
      update public.docs set data = data || jsonb_build_object('jpSt', 'Remboursée', 'jpRemb', jr) where col = 'besoins' and id = e.data->>'besoinId';
    elsif e.data ? 'g' then
      update public.docs b set data = jsonb_set(b.data, '{facs}', (select jsonb_agg(case when f->>'g' = e.data->>'g' then f || jsonb_build_object('remb', jsonb_build_object('le', jr, 'par', moi)) else f end) from jsonb_array_elements(b.data->'facs') f))
        where b.col = 'besoins' and b.id = e.data->>'besoinId' and jsonb_typeof(b.data->'facs') = 'array';
    end if;
  end loop;
  if n = 0 or n <> jsonb_array_length(p_ids) then raise exception 'Une partie est déjà remboursée : rouvrez la liste.'; end if;
  select max(c.data->>'date') into clo from public.docs c where c.col = 'clotures';
  if clo is not null and jr <= clo then jr := to_char(clo::date + 1, 'YYYY-MM-DD'); end if;
  r := jsonb_build_object('k', 'remb', 'statut', 'Remboursé', 'who', p_who, 'nom', left(coalesce(p_nom, ''), 80), 'montant', pm + pt, 'pM', pm, 'pT', pt, 'src', p_src, 'ids', p_ids, 'date', jr, 'by', moi, 'at', now_);
  insert into public.docs (col, id, data) values ('depdem', rid, r);
  return r || jsonb_build_object('id', rid);
end $$;
revoke all on function public.caisse_rembourser(text, jsonb, text, text) from public, anon;
grant execute on function public.caisse_rembourser(text, jsonb, text, text) to authenticated;

-- 5. Gérant : annuler un remboursement saisi par erreur, tant qu'il n'est pas compté ni clôturé
create or replace function public.caisse_remb_annuler(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d jsonb; e record;
begin
  if not public.est_admin() then raise exception 'Seul le gérant annule un remboursement.'; end if;
  perform pg_advisory_xact_lock(363);
  select x.data into d from public.docs x where x.col = 'depdem' and x.id = p_id and x.data->>'k' = 'remb' for update;
  if d is null or d->>'statut' <> 'Remboursé' then raise exception 'Ce remboursement est déjà annulé.'; end if;
  if exists (select 1 from public.docs v, jsonb_array_elements_text(v.data->'ids') i where v.col = 'enveloppes' and i like 'rb:' || p_id || ':%') then raise exception 'Ce remboursement est déjà compté dans la caisse.'; end if;
  if exists (select 1 from public.docs c where c.col = 'clotures' and c.data->>'date' >= d->>'date') then raise exception 'La caisse de ce jour est clôturée.'; end if;
  for e in select x.id, x.data from public.docs x where x.col = 'depdem' and x.data->>'remb' = p_id for update loop
    update public.docs set data = (data - 'remb' - 'rembLe') || '{"statut": "À rembourser"}'::jsonb where col = 'depdem' and id = e.id;
    if e.data->>'jp' = 'true' then update public.docs set data = (data - 'jpRemb') || '{"jpSt": "Confirmée"}'::jsonb where col = 'besoins' and id = e.data->>'besoinId';
    elsif e.data ? 'g' then update public.docs b set data = jsonb_set(b.data, '{facs}', (select jsonb_agg(case when f->>'g' = e.data->>'g' then f - 'remb' else f end) from jsonb_array_elements(b.data->'facs') f)) where b.col = 'besoins' and b.id = e.data->>'besoinId' and jsonb_typeof(b.data->'facs') = 'array'; end if;
  end loop;
  d := d || '{"statut": "Annulé"}'::jsonb;
  update public.docs set data = d where col = 'depdem' and id = p_id;
  return d;
end $$;
revoke all on function public.caisse_remb_annuler(text) from public, anon;
grant execute on function public.caisse_remb_annuler(text) to authenticated;

notify pgrst, 'reload schema';
-- Contrôle : le résultat doit afficher « prêt »
select 'j''ai payé, remboursements, argent confié (392 B)' as controle,
       case when exists (select 1 from pg_proc where proname = 'caisse_rembourser') and exists (select 1 from pg_proc where proname = 'caisse_attendue') and exists (select 1 from pg_proc where proname = 'caisse_verser') then 'prêt' else 'lancer d''abord les scripts 16 et 17' end as etat;
