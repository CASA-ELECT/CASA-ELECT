-- ============================================================================
--  CASA-ELECT · script 11 : suite de l'audit du 05/12/2026 (corrections 7 et 9)
--  À lancer une fois dans Supabase → SQL Editor → New query → Run (après le script 10).
--  Peut être relancé sans risque. Ne supprime aucune donnée et ne remplit pas la base.
--
--  7  Pointage contrôlé par la base, à l'heure du serveur (heure de Tunis) :
--     - l'heure d'entrée ou de reprise doit être l'heure réelle (10 min d'écart toléré) ;
--     - l'heure de sortie ne peut pas être dans le futur (une sortie déclarée plus tôt reste possible, remarque 44) ;
--     - un jour passé ne se modifie plus, sauf pour déclarer une sortie oubliée ;
--     - un jour de pointage ne se supprime pas.
--     Ces contrôles s'appliquent à l'employé sur SA fiche ; l'administrateur (ou la RH) corrige comme avant.
--  9  Numérotation : une pièce ne peut plus être remplacée par une autre pièce qui aurait pris le même numéro.
-- ============================================================================

-- Heure du serveur pour l'application (l'horloge du téléphone peut être fausse)
create or replace function public.heure_serveur() returns bigint
language sql stable as $$ select (extract(epoch from now()) * 1000)::bigint $$;
revoke all on function public.heure_serveur() from public, anon;
grant execute on function public.heure_serveur() to authenticated;

-- 7. Contrôle du pointage
create or replace function public.pointage_controle() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  t timestamp := now() at time zone 'Africa/Tunis';
  auj text := to_char(t, 'YYYY-MM-DD');
  hmin text := to_char(t - interval '10 minutes', 'HH24:MI');
  hmax text := to_char(t + interval '5 minutes', 'HH24:MI');
  k text; o jsonb; n jsonb; od jsonb; nd jsonb; i int;
begin
  if new.col <> 'pointages' or new.id <> coalesce(auth.uid()::text, '') or public.est_admin() then return new; end if;
  if t::time < time '00:10' or t::time > time '23:50' then hmin := '00:00'; hmax := '23:59'; end if;  -- autour de minuit
  -- l'application enregistre par « insertion ou mise à jour » : on compare toujours avec la fiche déjà en base
  od := coalesce(case when tg_op = 'UPDATE' then old.data->'days' else (select d.data->'days' from public.docs d where d.col = new.col and d.id = new.id) end, '{}'::jsonb);
  nd := coalesce(new.data->'days', '{}'::jsonb);
  for k in select jsonb_object_keys(od) loop
    if not nd ? k then raise exception 'Pointage : un jour pointé ne peut pas être supprimé.'; end if;
  end loop;
  for k in select jsonb_object_keys(nd) loop
    o := od->k; n := nd->k;
    if o is not null and o = n then continue; end if;
    if k > auj then raise exception 'Pointage refusé : date future (%). Vérifiez la date de votre téléphone.', k; end if;
    if k < auj then
      -- jour passé : seulement déclarer une sortie oubliée
      if o is null or coalesce(n->>'d', '') <> coalesce(o->>'d', '') or coalesce(n->'gaps', '[]') <> coalesce(o->'gaps', '[]')
         or (coalesce(o->>'f', '') <> '' and coalesce(n->>'f', '') <> coalesce(o->>'f', '')) then
        raise exception 'Pointage : un jour passé ne peut plus être modifié (seulement déclarer une sortie oubliée).';
      end if;
      continue;
    end if;
    -- aujourd'hui
    if coalesce(o->>'d', '') = '' then
      if coalesce(n->>'d', '') <> '' and (n->>'d' < hmin or n->>'d' > hmax) then
        raise exception 'Pointage refusé : l''heure d''entrée (%) n''est pas l''heure actuelle (%). Mettez votre téléphone à l''heure.', n->>'d', to_char(t, 'HH24:MI');
      end if;
    elsif coalesce(n->>'d', '') <> o->>'d' then
      raise exception 'Pointage : l''heure d''entrée ne se modifie pas (demandez à l''administrateur).';
    end if;
    -- reprises : les anciennes restent telles quelles, une nouvelle reprise est à l'heure actuelle
    for i in 0 .. coalesce(jsonb_array_length(n->'gaps'), 0) - 1 loop
      if i < coalesce(jsonb_array_length(o->'gaps'), 0) then
        if (n->'gaps'->i->>'d') is distinct from (o->'gaps'->i->>'d') or (n->'gaps'->i->>'f') is distinct from (o->'gaps'->i->>'f') then
          raise exception 'Pointage : une période déjà pointée ne se modifie pas.';
        end if;
      elsif (n->'gaps'->i->>'d') < hmin or (n->'gaps'->i->>'d') > hmax then
        raise exception 'Pointage refusé : l''heure de reprise (%) n''est pas l''heure actuelle (%).', n->'gaps'->i->>'d', to_char(t, 'HH24:MI');
      end if;
    end loop;
    if coalesce(jsonb_array_length(n->'gaps'), 0) < coalesce(jsonb_array_length(o->'gaps'), 0) then
      raise exception 'Pointage : une période déjà pointée ne se supprime pas.';
    end if;
    -- sortie : jamais dans le futur ; l'heure réelle du pointage (fpt) doit être l'heure actuelle
    if coalesce(n->>'f', '') <> '' and coalesce(n->>'f', '') <> coalesce(o->>'f', '') then
      if n->>'f' > hmax then raise exception 'Pointage refusé : heure de sortie (%) dans le futur.', n->>'f'; end if;
      if coalesce(n->>'fpt', '') <> '' and (n->>'fpt' < hmin or n->>'fpt' > hmax) then
        raise exception 'Pointage refusé : l''heure du téléphone n''est pas l''heure actuelle (%).', to_char(t, 'HH24:MI');
      end if;
      if coalesce(n->>'fpt', '') = '' and n->>'f' < hmin then
        raise exception 'Pointage refusé : l''heure de sortie (%) n''est pas l''heure actuelle (%).', n->>'f', to_char(t, 'HH24:MI');
      end if;
    end if;
  end loop;
  return new;
end $$;
drop trigger if exists docs_pointage on public.docs;
create trigger docs_pointage before insert or update on public.docs for each row execute function public.pointage_controle();

-- 9. Une pièce numérotée ne peut pas être remplacée par une autre (même numéro pris par deux postes)
create or replace function public.piece_unique() returns trigger
language plpgsql as $$
begin
  if coalesce(old.data->>'opId', '') <> '' and coalesce(new.data->>'opId', '') <> '' and new.data->>'opId' <> old.data->>'opId' then
    raise exception 'Numéro déjà pris par un autre poste (%) : réessayez, le numéro suivant sera utilisé.', coalesce(old.data->>'numero', old.id);
  end if;
  return new;
end $$;
drop trigger if exists docs_piece_unique on public.docs;
create trigger docs_piece_unique before update on public.docs for each row execute function public.piece_unique();

notify pgrst, 'reload schema';

select 'script 11 installé' as resultat;
