# Kit d'autonomie CASA-ELECT

À garder **sur le disque externe** (copie de ce dépôt) et sur GitHub. Avec ce kit, l'application peut être réinstallée sans aide.

| Élément | Où |
| --- | --- |
| Code source complet de l'application | ce dépôt : `index.html` (application), `sbshim.js` (connexion à Supabase), `sw.js` + `manifest.webmanifest` (installation sur téléphone), `recu.html` (reçu client), `avis.html` (avis client), `lib/`, logos, `codes-postaux.json` |
| Scripts de la base (dans l'ordre) | `sql/01…` à `sql/11…` (01 base, 02 compléments, 03 droits / factures verrouillées / stock, 04 rapidité, 05 notifications programmées, 06 reçu public, 07 avis client, 08 espace & archives, 09 notifications de suivi, 10 sécurité et rapidité de l'audit du 05/12/2026, 11 pointage à l'heure du serveur et numéros uniques) |
| Fonction des notifications et mails | `supabase/functions/rappels/index.ts` (secrets : VAPID_PUBLIC, VAPID_PRIVATE, CRON_SECRET, et pour les mails BREVO_KEY, MAIL_EXPEDITEUR, SITE_URL) — guides `docs/NOTIFICATIONS.md`, `docs/RECUS-CLIENTS.md` |
| Fonction de création des comptes du personnel | `supabase/functions/comptes/index.ts` (aucun secret ; permet de fermer l'inscription libre) |
| Guide de réinstallation pas à pas | `docs/REINSTALLATION.md` |
| Guide de restauration d'une sauvegarde | `docs/RESTAURATION.md` |
| Sauvegarde en ligne chaque nuit | `outils/sauvegarde-en-ligne/` |
| Sauvegarde PC + disque externe | `outils/sauvegarde-pc/` |
| Documentation technique, manuel, guides par profil | projet Claude « application web » |

## Vos accès : à protéger absolument
Perdre un de ces accès, c'est perdre le contrôle de l'application.

1. **E-mail du gérant** (celui des comptes GitHub et Supabase) : activez la double authentification.
2. **GitHub** : Settings → Password and authentication → **Two-factor authentication** → application d'authentification sur votre téléphone. Téléchargez les **codes de secours** (recovery codes).
3. **Supabase** : Account → Security → **Multi-factor authentication**.
4. **Imprimez** les codes de secours GitHub, le mot de passe de la base Supabase, le mot de passe des sauvegardes chiffrées (`BACKUP_PASSPHRASE`) et les valeurs des secrets de la fonction « rappels » (document privé du projet Claude `claude/supabase/cles-notifications.md`). Rangez le papier dans un endroit sûr, hors du magasin (et une copie chez une personne de confiance).

Une fois par an : vérifiez que vous pouvez encore vous connecter partout avec ces codes.

## Copier le kit sur le disque externe
GitHub → dépôt CASA-ELECT → **Code → Download ZIP**, puis copiez le ZIP sur le disque `CASA-SAUV` et sur le PC (à refaire après chaque mise à jour importante). Le dépôt GitHub contient toujours la dernière version.

## Ce qui n'est PAS dans ce dépôt (volontairement)
- **Les données** : dans Supabase, et dans les sauvegardes (`D:\sauv ERP CASA ELECT`, dépôt privé `casa-elect-sauvegardes`, disque CASA-SAUV).
- **Les clés secrètes** (clé `sb_secret_…`, CRON_SECRET, VAPID_PRIVATE, BREVO_KEY, BACKUP_PASSPHRASE) : jamais dans le code ; seulement dans Supabase / GitHub Secrets / config.json du PC / papier.
- **Le fichier de reprise OpenConcerto** (reprise.json) : seulement sur le PC du gérant.
