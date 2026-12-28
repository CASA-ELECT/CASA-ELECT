-- CASA-ELECT · script 14 : limite d'enregistrements par compte (remarque 284, 28/12/2026)
-- Supabase → SQL Editor → New query → coller → Run. Peut être relancé. N'efface et ne modifie aucune fiche.
-- But : un compte d'employé utilisé par un robot ne peut ni remplir la base, ni bloquer l'application.
--   • 120 nouvelles fiches par minute et 1 000 par heure (demandes, tickets, devis…)
--   • 12 000 enregistrements par heure en tout (stock, prix, mouvements, modifications, suppressions)
-- Au-delà : l'enregistrement est refusé jusqu'à la minute ou l'heure suivante, et chaque administrateur reçoit une notification.
-- L'administrateur n'est pas limité (imports, restauration). Pour enlever la limite : drop trigger docs_cadence on public.docs;

-- 1. Compteurs : une seule ligne par compte, elle ne grossit pas
create table if not exists public.cadence (
  user_id uuid primary key,
  minute timestamptz not null, n_minute int not null default 0,
  heure timestamptz not null, n_heure int not null default 0, n_total int not null default 0);
alter table public.cadence enable row level security;
revoke all on public.cadence from anon, authenticated;

-- 2. Contrôle de chaque enregistrement
create or replace function public.cadence_controle() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  u uuid := auth.uid(); m timestamptz := date_trunc('minute', now()); h timestamptz := date_trunc('hour', now());
  neuf int := 0; c public.cadence%rowtype; t text;
  max_minute constant int := 120; max_heure constant int := 1000; max_total constant int := 12000;
begin
  -- rien à compter : tâches internes de la base, administrateur, alerte écrite plus bas
  if u is null or pg_trigger_depth() > 1 or public.est_admin() then return null; end if;
  -- fiches créées en grand nombre par le travail normal (vente, import, inventaire) : comptées seulement dans le total
  if tg_op = 'INSERT' and new.col not in ('articles', 'couts', 'prixhist', 'mouvements', 'clients', 'fournisseurs', 'services', 'comptages', 'notifs', 'counters', 'journal') then neuf := 1; end if;

  insert into public.cadence as k (user_id, minute, n_minute, heure, n_heure, n_total) values (u, m, neuf, h, neuf, 1)
  on conflict (user_id) do update set
    n_minute = case when k.minute = m then k.n_minute else 0 end + neuf, minute = m,
    n_heure = case when k.heure = h then k.n_heure else 0 end + neuf,
    n_total = case when k.heure = h then k.n_total else 0 end + 1, heure = h
  returning * into c;

  if (neuf = 1 and (c.n_minute > max_minute or c.n_heure > max_heure)) or c.n_total > max_total then
    raise exception 'Trop d''enregistrements en peu de temps avec ce compte. Attendez quelques minutes, puis réessayez. L''administrateur est prévenu.';
  end if;

  -- limite tout juste atteinte : une notification par heure à chaque administrateur
  if (neuf = 1 and (c.n_minute = max_minute or c.n_heure = max_heure)) or c.n_total = max_total then
    select coalesce(nom, email, 'Un compte') into t from public.profils where user_id = u;
    insert into public.docs (col, id, data)
      select 'notifs', p.user_id || '~cadence' || to_char(h, 'YYYYMMDDHH24') || '~0~' || u,
             jsonb_build_object('to', p.user_id, 't', 'Trop d''enregistrements avec un compte',
               'b', coalesce(t, 'Un compte') || ' : ' || c.n_total || ' enregistrements cette heure. Les suivants sont refusés un moment. Vérifiez avec cette personne ; en cas de doute, bloquez son accès dans Personnel.',
               'url', './#equipe', 'cat', 'admin', 'at', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
               'by', '', 'byNom', 'Application', 'lu', false, 'push', false)
        from public.profils p where p.role = 'admin' and p.actif
      on conflict (col, id) do nothing;
  end if;
  return null;
end $$;
revoke execute on function public.cadence_controle() from public, anon, authenticated;

drop trigger if exists docs_cadence on public.docs;
create trigger docs_cadence after insert or update or delete on public.docs for each row execute function public.cadence_controle();

-- 3. Contrôle : le résultat doit afficher « prêt »
select 'limite d''enregistrements par compte' as controle,
       case when exists (select 1 from pg_trigger where tgname = 'docs_cadence' and tgenabled <> 'D') then 'prêt' else 'à refaire' end as etat;
