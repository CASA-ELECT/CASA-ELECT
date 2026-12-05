# Réinstaller l'application sur un nouveau compte Supabase (pas à pas)

Durée : environ 45 minutes. Il faut : ce dépôt GitHub (ou sa copie sur le disque externe), une sauvegarde récente, un e-mail.

## 1. Nouvelle base Supabase
1. https://supabase.com → **New project** (région Europe, mot de passe de base noté sur papier).
2. **SQL Editor → New query** : collez puis **Run**, dans l'ordre, les scripts du dossier `sql/` : `01` à `11` (le `05` après avoir mis la valeur de CRON_SECRET, voir `NOTIFICATIONS.md`). Chacun doit se terminer sans erreur.
3. **Authentication → Sign In / Providers → Email** : désactivez **Confirm email**.
4. **Authentication → URL Configuration** : Site URL = `https://casa-elect.github.io/CASA-ELECT/` (ou la nouvelle adresse), et la même adresse dans Redirect URLs.
5. **Project Settings → API Keys** : notez l'URL du projet et la clé **publishable** (`sb_publishable_…`).

## 2. Le site
1. Dans `sbshim.js`, ligne `const CFG = …`, remplacez l'URL et la clé publishable par les nouvelles. Enregistrez (commit) sur GitHub.
2. GitHub → dépôt → **Settings → Pages** : Source = branche `main`, dossier `/` (racine).
3. Ouvrez l'adresse du site : **Créer mon compte** avec l'e-mail du gérant. **Le premier compte créé devient administrateur.**
4. Déployez la fonction `comptes` (fichier `supabase/functions/comptes/index.ts`, aucun secret, Verify JWT laissé activé), puis **Authentication → Sign In / Providers → Allow new users to sign up : OFF** (les comptes du personnel sont créés par la fonction).

## 3. Les données
1. **Sauvegarde → Restaurer → Tout** avec la dernière copie (voir `RESTAURATION.md`).
2. **Personnel** : recréez les accès des employés (bouton « Créer l'accès »), puis **Rôles & droits → Enregistrer**.
3. Remettez en place les sauvegardes automatiques (`outils/`) avec la nouvelle clé secrète.

## 4. Notifications et mails
1. **Edge Functions** : fonction `rappels` (fichier `supabase/functions/rappels/index.ts`), Verify JWT désactivé, secrets VAPID_PUBLIC, VAPID_PRIVATE, CRON_SECRET (+ BREVO_KEY, MAIL_EXPEDITEUR, SITE_URL pour les mails) — voir `NOTIFICATIONS.md` et `RECUS-CLIENTS.md`.
2. Script `sql/05` avec la même valeur de CRON_SECRET.
