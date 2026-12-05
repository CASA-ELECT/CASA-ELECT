// CASA-ELECT  Edge Function  comptes  : creation des comptes du personnel par l'administrateur (audit du 05/12/2026).
// Permet de fermer l'inscription libre dans Supabase (Authentication > Sign In / Providers > Allow new users to sign up : OFF).
// Aucun secret a ajouter : SUPABASE_URL et SUPABASE_SERVICE_ROLE_KEY sont fournis automatiquement par Supabase.
// Deploiement : Edge Functions > Deploy a new function > nom "comptes" > coller ce fichier > Deploy.
import {createClient} from 'npm:@supabase/supabase-js@2.45.4';

const CORS = {'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS'};
const rep = (code: number, o: unknown) => new Response(JSON.stringify(o), {status: code, headers: {...CORS, 'Content-Type': 'application/json'}});

Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response('ok', {headers: CORS});
  if (req.method !== 'POST') return rep(405, {erreur: 'methode'});
  const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {auth: {persistSession: false}});
  // 1. qui appelle ? seulement un administrateur actif
  const jeton = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  const {data: u, error: eu} = await sb.auth.getUser(jeton);
  if (eu || !u || !u.user) return rep(401, {erreur: 'Connexion requise.'});
  const {data: p} = await sb.from('profils').select('role, actif').eq('user_id', u.user.id).maybeSingle();
  if (!p || p.role !== 'admin' || !p.actif) return rep(403, {erreur: 'Réservé à l\'administrateur.'});
  // 2. controle des donnees
  let b: {email?: string, password?: string, nom?: string} = {};
  try { b = await req.json(); } catch (_) { return rep(400, {erreur: 'Données invalides.'}); }
  const email = String(b.email || '').trim().toLowerCase(), password = String(b.password || ''), nom = String(b.nom || '').slice(0, 120);
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return rep(400, {erreur: 'E-mail invalide.'});
  if (password.length < 8) return rep(400, {erreur: 'Mot de passe : 8 caractères minimum.'});
  // 3. creation : e-mail deja confirme, mot de passe provisoire a changer a la premiere connexion
  const {data, error} = await sb.auth.admin.createUser({email, password, email_confirm: true, user_metadata: {nom, mdpProvisoire: true}});
  if (error) return rep(/registered|already|exists/i.test(error.message) ? 409 : 400, {erreur: /registered|already|exists/i.test(error.message) ? 'Cet e-mail a déjà un compte.' : error.message});
  return rep(200, {id: data.user.id});
});
