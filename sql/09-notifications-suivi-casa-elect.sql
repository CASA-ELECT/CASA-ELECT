-- (25/12) Protection : une version plus récente est déjà installée, ce script ne doit plus être relancé seul.
do $$ begin
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'doc_par_op') then
    raise exception 'Script déjà remplacé par le script 10 : ne pas le relancer.';
  end if;
end $$;

-- ============================================================================
--  CASA-ELECT · script 9 : notifications de suivi (remarque 81)
--  À lancer une fois dans Supabase → SQL Editor (après le script 3).
--  Les notifications (collection « notifs ») ne sont lisibles que par leur destinataire
--  (et par celui qui les a créées) ; tout employé actif peut en créer pour un collègue.
--  Identifiant d'une notification : <destinataire>~<sujet>~<minute>~<auteur>
--  Rien n'est effacé par ce script.
-- ============================================================================

create or replace function public.peut(p_col text, p_id text, p_ecrire boolean) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c text := split_part(p_col, '/', 1); r public.regles%rowtype;
begin
  if c = 'requests' and p_id = auth.uid()::text and auth.uid() is not null then return true; end if;
  if not public.est_actif() then return false; end if;
  if public.est_admin() then return true; end if;
  if c = 'notifs' then
    return p_ecrire or split_part(p_id, '~', 1) = auth.uid()::text or split_part(p_id, '~', 4) = auth.uid()::text;
  end if;
  select * into r from public.regles where col = c;
  if found and p_id = auth.uid()::text and (case when p_ecrire then r.soi_ecrire else r.soi_lire end) then return true; end if;
  if exists (select 1 from public.droits where col = c) then
    return public.niveau(c) >= (case when p_ecrire then 2 else 1 end);
  end if;
  if found then return (case when p_ecrire then r.ecrire else r.lire end) = 'tous'; end if;
  return true;  -- collections techniques (compteurs, verrous, journal, mouvements…)
end $$;

create or replace function public.peut_effacer(p_col text, p_id text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c text := split_part(p_col, '/', 1);
begin
  if not public.est_actif() then return false; end if;
  if public.est_admin() then return true; end if;
  if c = 'notifs' then return split_part(p_id, '~', 1) = auth.uid()::text; end if;
  if exists (select 1 from public.droits where col = c) then return public.niveau(c) >= 3; end if;
  return public.peut(p_col, p_id, true);
end $$;

select 'script 9 installé' as resultat;
