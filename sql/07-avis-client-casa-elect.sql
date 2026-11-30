-- CASA-ELECT  Script SQL 7 : avis du client apres une intervention (remarque 69)
-- A executer UNE fois dans Supabase : SQL Editor > New query > coller > Run (avec ou apres le script 6).
-- Effet : le client qui recoit le lien d'avis (mail ou WhatsApp) peut voir le nom de l'intervention et donner
-- une note de 1 a 5 + un commentaire, pour CETTE intervention seulement, sans compte. Modifiable pendant 7 jours.
-- Le lien contient un code aleatoire d'environ 32 caracteres ; aucune autre donnee n'est lisible ni modifiable.

create or replace function public.avis_public(k text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when length(coalesce(k, '')) < 24 then null else (
    select jsonb_build_object(
      'titre', d.data->>'titre', 'date', d.data->>'date', 'client', d.data->>'client', 'avis', d.data->'avisClient',
      'societe', (select jsonb_build_object('raison', s.data->>'raison', 'tel', s.data->>'tel', 'logo', s.data->>'logo',
                  'google', s.data->>'avisGoogle', 'facebook', s.data->>'avisFb', 'instagram', s.data->>'avisInsta')
                  from docs s where s.col = 'settings' and s.id = 'company'))
    from docs d where d.col = 'interventions' and d.data->>'avisLien' = k limit 1) end
$$;

create or replace function public.avis_public_set(k text, note int, commentaire text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; deja timestamptz;
begin
  if length(coalesce(k, '')) < 24 or note is null or note < 1 or note > 5 then return jsonb_build_object('ok', false, 'erreur', 'invalide'); end if;
  select id, data into r from docs where col = 'interventions' and data->>'avisLien' = k limit 1;
  if not found then return jsonb_build_object('ok', false, 'erreur', 'introuvable'); end if;
  deja := nullif(r.data->'avisClient'->>'premier', '')::timestamptz;
  if deja is not null and deja < now() - interval '7 days' then return jsonb_build_object('ok', false, 'erreur', 'delai'); end if;
  update docs set data = data || jsonb_build_object('avisClient', jsonb_build_object(
      'note', note, 'commentaire', left(coalesce(commentaire, ''), 1000), 'le', now(), 'premier', coalesce(deja, now())))
    where col = 'interventions' and id = r.id;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.avis_public(text) from public;
revoke all on function public.avis_public_set(text, int, text) from public;
grant execute on function public.avis_public(text) to anon, authenticated;
grant execute on function public.avis_public_set(text, int, text) to anon, authenticated;
