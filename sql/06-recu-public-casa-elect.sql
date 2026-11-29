-- CASA-ELECT  Script SQL 6 : page publique du recu de paiement (remarque 60)
-- A executer UNE fois dans Supabase : SQL Editor > New query > coller > Run.
-- Effet : un client qui recoit le lien d'un recu (mail ou WhatsApp) peut voir CE recu, et seulement lui,
-- sans compte. Le lien contient un code aleatoire d'environ 32 caracteres, impossible a deviner.
-- Aucune autre donnee de la base n'est lisible sans connexion.

create or replace function public.recu_public(k text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when length(coalesce(k, '')) < 24 then null else (
    select jsonb_build_object(
      'numero', d.data->>'numero', 'date', d.data->>'date', 'client', d.data->'client'->>'nom',
      'intervention', d.data->>'intervention', 'montant', d.data->'montant', 'mode', d.data->>'mode',
      'chq', d.data->'chq', 'statut', d.data->>'statut', 'noms', d.data->'noms',
      'societe', (select jsonb_build_object('raison', s.data->>'raison', 'adresse', s.data->>'adresse', 'tel', s.data->>'tel',
                  'email', s.data->>'email', 'mf', s.data->>'mf', 'rc', s.data->>'rc', 'site', s.data->>'site', 'logo', s.data->>'logo')
                  from docs s where s.col = 'settings' and s.id = 'company'))
    from docs d
    where d.col = 'recus' and d.data->>'lien' = k and coalesce(d.data->>'lienOff', '') <> 'true'
    limit 1) end
$$;
revoke all on function public.recu_public(text) from public;
grant execute on function public.recu_public(text) to anon, authenticated;
