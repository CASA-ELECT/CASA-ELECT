-- CASA-ELECT · script 16 : caisse du magasin, comptage du soir et passation (remarque 363 B, 01/01/2027)
-- Supabase → SQL Editor → New query → coller → Run (après le script 15). Peut être relancé. N'efface et ne modifie aucune fiche.
-- Rien ne change pour le personnel tant que l'administrateur n'a pas mis en service la caisse du magasin dans l'application.
--   • le montant attendu est calculé par la base : ventes du comptoir + argent reçu par le bureau − dépenses confirmées − remboursements
--     (l'argent reçu ou dépensé par le gérant hors du magasin n'est pas compté) ;
--   • un comptage enregistré ne se modifie plus, sauf par le gérant ; un technicien ne voit rien de tout cela.

-- 1. Droits : écriture par l'administrateur seulement ; lecture des comptages par le magasin, et de ses propres manques par chacun
insert into public.regles (col, lire, ecrire, soi_lire, soi_ecrire) values
  ('enveloppes', 'admin', 'admin', false, false), ('depdem', 'admin', 'admin', false, false),
  ('manques', 'admin', 'admin', false, false), ('oublisc', 'admin', 'admin', false, false)
on conflict (col) do update set lire = excluded.lire, ecrire = excluded.ecrire, soi_lire = excluded.soi_lire, soi_ecrire = excluded.soi_ecrire;

create or replace function public.est_magasin() returns boolean
language sql stable security definer set search_path = public as $$
  select public.est_actif() and (public.est_admin() or public.mes_roles() && array['comptoir', 'commercial'])
$$;
revoke all on function public.est_magasin() from public, anon;
grant execute on function public.est_magasin() to authenticated;

drop policy if exists "docs : caisse du magasin" on public.docs;
create policy "docs : caisse du magasin" on public.docs for select to authenticated using (
  (col in ('enveloppes', 'depdem') and (select public.est_magasin()))
  or (col in ('manques', 'oublisc') and id like (select auth.uid())::text || '\_%' and (select public.est_actif())));
-- demander une dépense : une demande à son nom, pas encore décidée
drop policy if exists "docs : demander une dépense" on public.docs;
create policy "docs : demander une dépense" on public.docs for insert to authenticated with check (
  col = 'depdem' and (select public.est_magasin()) and data->>'by' = (select auth.uid())::text and data->>'statut' = 'Demandée');

-- 2. Argent et pièces du magasin pas encore comptés, pour une journée
create or replace function public.caisse_lignes(p_date text) returns table (id text, t text, m numeric, num text, cl text, piece text, jour text)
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
      (p.data->>'montant')::numeric mt, p.data->>'numero' nu, coalesce(x.data->'client'->>'nom', '') c, concat_ws(' · ', nullif(p.data->>'piece', ''), nullif(p.data->>'banque', ''), nullif(p.data->>'echeance', '')) pc, coalesce(p.data->>'at', p.data->>'date' || 'T12:00:00Z') le
    from public.docs p left join public.docs x on x.col = case when p.data->>'kind' = 'tic' then 'tickets' else 'factures' end and x.id = coalesce(p.data->>'docId', p.data->>'factureId')
    where p.col = 'paiements' and p.modifie_le >= lim and coalesce(p.data->>'annule', '') <> 'true'
      and case when p.data ? 'tiroir' then p.data->>'tiroir' = 'true'
               when coalesce(p.data->>'corrDe', '') <> '' and p.data->>'by' in (select u from adm) then false
               else p.data->>'kind' = 'tic' or x.data->>'source' = 'comptoir' or not (coalesce(p.data->>'by', '') in (select u from adm)) end
    union all
    -- reçus encaissés par le bureau, et argent d'un technicien remis au bureau
    select 'r:' || r.id, case r.data->>'mode' when 'Espèces' then 'esp' when 'Carte bancaire' then 'tpe' when 'Carte' then 'tpe' when 'Chèque' then 'chq' when 'Traite' then 'chq' when 'Virement' then 'vir' end,
      (r.data->>'montant')::numeric, r.data->>'numero', coalesce(r.data->'client'->>'nom', ''), concat_ws(' · ', nullif(r.data->>'cheque', ''), nullif(r.data->'chq'->>'num', ''), nullif(r.data->>'banque', '')),
      case when r.data->>'source' = 'interv' then r.data->>'reverseLe' else coalesce(r.data->>'at', r.data->>'date' || 'T12:00:00Z') end
    from public.docs r where r.col = 'recus' and r.modifie_le >= lim and coalesce(r.data->>'statut', '') !~ '^Annul'
      and case when r.data->>'source' = 'interv' then r.data->>'reverse' = 'true' and not (coalesce(r.data->>'reversePar', '') in (select u from adm)) else not (coalesce(r.data->>'by', '') in (select u from adm)) end
    union all
    select 'b:' || b.id, 'remb', -(b.data->>'montant')::numeric, b.data->>'avoir', coalesce(b.data->>'client', ''), '', coalesce(b.data->>'at', b.data->>'date' || 'T12:00:00Z')
    from public.docs b where b.col = 'remboursements' and b.modifie_le >= lim and b.data->>'mode' = 'Espèces' and not (coalesce(b.data->>'by', '') in (select u from adm))
    union all
    select 'd:' || d.id, 'dep', -(d.data->>'montant')::numeric, d.data->>'libelle', '', '', coalesce(d.data->>'at', d.data->>'date' || 'T12:00:00Z')
    from public.docs d where d.col = 'depenses' and d.modifie_le >= lim and d.data->>'tiroir' = 'true' and d.data->>'mode' = 'Espèces' and coalesce(d.data->>'statut', '') <> 'À confirmer'
  ), Y as (select X.*, to_char((X.le)::timestamptz at time zone 'Africa/Tunis', 'YYYY-MM-DD') j from X where X.k is not null and X.le is not null)
  select Y.i, Y.k, Y.mt, coalesce(Y.nu, ''), Y.c, coalesce(Y.pc, ''), Y.j from Y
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

-- administrateur : journées avec de l'argent pas encore compté
create or replace function public.caisse_non_comptee() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; a text := to_char(now() at time zone 'Africa/Tunis', 'YYYY-MM-DD');
begin
  if not public.est_admin() then return '{}'::jsonb; end if;
  with d as (select to_char(g, 'YYYY-MM-DD') j from generate_series((now() at time zone 'Africa/Tunis')::date - 31, (now() at time zone 'Africa/Tunis')::date, interval '1 day') g),
  deja as (select distinct e.data->>'date' j from public.docs e where e.col = 'enveloppes')
  select coalesce(jsonb_object_agg(j, jsonb_build_object('n', n, 'esp', esp)), '{}'::jsonb) into r from (
    select l.jour j, count(distinct l.id) n, sum(l.m) filter (where l.t in ('esp', 'remb', 'dep')) esp
    from (select distinct x.* from d cross join lateral public.caisse_lignes(d.j) x where d.j = a or d.j not in (select deja.j from deja)) l group by l.jour) q;
  return r;
end $$;
revoke all on function public.caisse_non_comptee() from public, anon;
grant execute on function public.caisse_non_comptee() to authenticated;

-- 3. Enregistrer le comptage : la base recalcule tout, l'écran n'envoie que ce qui a été compté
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
  e := jsonb_build_object('date', j, 'at', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'by', u, 'statut', 'À confirmer',
    'attendu', round(rem, 3), 'esp', round(esp, 3), 'fonds', a->'fonds', 'fondsAv', a->'fondsAv', 'ecart', ec, 'motif', motif, 'tot', G, 'lignes', l, 'manq', manq,
    'ids', (select coalesce(jsonb_agg(x->'id'), '[]'::jsonb) from jsonb_array_elements(l) x where x->>'t' not in ('tpe', 'chq') or (x->>'ok')::boolean))
    || case when (a->>'sansFonds')::boolean then '{}'::jsonb else jsonb_build_object('fondsC', round(fo, 3)) end;
  insert into public.docs (col, id, data) values ('enveloppes', nid, e);
  return e || jsonb_build_object('id', nid);
end $$;
revoke all on function public.caisse_compter(jsonb) from public, anon;
grant execute on function public.caisse_compter(jsonb) to authenticated;

-- 4. Un paiement déjà compté ne change plus, sauf par le gérant
create or replace function public.paiement_compte() returns trigger
language plpgsql security definer set search_path = public as $$
declare dd text;
begin
  if new.col not in ('paiements', 'tickets') or auth.uid() is null or public.est_admin() then return new; end if;
  if new.col = 'paiements' then
    if (new.data->'montant') is not distinct from (old.data->'montant') and (new.data->'mode') is not distinct from (old.data->'mode') and (new.data->'annule') is not distinct from (old.data->'annule') then return new; end if;
    if coalesce(new.data->>'effet', '') = 'Impayé' and old.data->>'mode' in ('Chèque', 'Traite') then return new; end if;
    if exists (select 1 from public.docs e where e.col = 'enveloppes' and e.modifie_le > now() - interval '60 days' and e.data->'ids' ? ('p:' || new.id)) then raise exception 'La caisse de ce jour est déjà comptée : utilisez « Demander une correction ».'; end if;
  elsif (new.data->'lignes') is distinct from (old.data->'lignes') or (new.data->'totals') is distinct from (old.data->'totals') then
    dd := old.data->>'date';
    if exists (select 1 from public.docs e, public.docs p where e.col = 'enveloppes' and e.data->>'date' >= dd and p.col = 'paiements' and p.modifie_le >= dd::date and p.data->>'docId' = new.id and e.data->'ids' ? ('p:' || p.id)) then
      raise exception 'La caisse de ce jour est déjà comptée : utilisez « Demander une correction ».'; end if;
  end if;
  return new;
end $$;
revoke execute on function public.paiement_compte() from public, anon, authenticated;
drop trigger if exists docs_paiement_compte on public.docs;
create trigger docs_paiement_compte before update on public.docs for each row execute function public.paiement_compte();

notify pgrst, 'reload schema';
-- Contrôle : le résultat doit afficher « prêt »
select 'caisse du magasin (363 B)' as controle,
       case when exists (select 1 from pg_proc where proname = 'caisse_compter') and exists (select 1 from pg_policies where policyname = 'docs : caisse du magasin') then 'prêt' else 'à refaire' end as etat;
