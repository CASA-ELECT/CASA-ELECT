# Reçu de paiement envoyé au client (remarque 60) — à installer au bureau

Ce qui marche déjà sans installation :
- le technicien note l'encaissement dans la fiche d'intervention (rien à imprimer) ;
- le magasin voit « Reçus de paiement à envoyer aux clients » (tableau de bord et menu Reçus) et envoie le message WhatsApp depuis le téléphone du magasin (bouton « WhatsApp », puis Envoyer) ;
- tant que l'étape 1 n'est pas faite, le message WhatsApp contient le reçu en texte (sans lien).

## 1. Activer le lien du reçu (5 min)
Supabase → SQL Editor → New query → coller le contenu de `sql/06-recu-public-casa-elect.sql` → Run.
Ensuite les messages contiennent le lien `…/recu.html#k=…` (reçu en ligne, téléchargeable en PDF).

## 2. Mail automatique (15 min, facultatif)
1. Créer un compte gratuit sur brevo.com (offre gratuite : 300 mails par jour).
2. Brevo → Senders : ajouter et valider l'adresse d'envoi (ex. l'adresse mail de CASA-ELECT).
3. Brevo → SMTP & API → API Keys : créer une clé.
4. Supabase → Edge Functions → Secrets : ajouter `BREVO_KEY` (la clé), `MAIL_EXPEDITEUR` (l'adresse validée), `SITE_URL` = `https://casa-elect.github.io/CASA-ELECT/`.
5. Redéployer la fonction « rappels » (copier `supabase/functions/rappels/index.ts` depuis GitHub → Edge Functions → rappels → Code → Deploy).
Le mail part dans les 5 minutes pour chaque client qui a une adresse e-mail dans sa fiche.
La même mise à jour de « rappels » envoie aussi la notification « Reçu à envoyer au client » sur le téléphone du magasin.
