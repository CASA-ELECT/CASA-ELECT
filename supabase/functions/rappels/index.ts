// CASA-ELECT  Edge Function  rappels  : envoie les notifications de l'agenda sur les telephones.
// Appelee toutes les 5 minutes par la base (script SQL 5). Secrets a definir dans Supabase  Edge Functions  Secrets :
//   VAPID_PUBLIC, VAPID_PRIVATE (cles de notification), CRON_SECRET (mot de passe partage avec le script SQL 5).
// SUPABASE_URL et SUPABASE_SERVICE_ROLE_KEY sont fournis automatiquement par Supabase.
// Remarque 60 (facultatif) : envoi automatique du recu de paiement par mail (Brevo, offre gratuite).
//   Secrets : BREVO_KEY (cle API Brevo), MAIL_EXPEDITEUR (adresse validee dans Brevo), SITE_URL (adresse du site, ex. https://casa-elect.github.io/CASA-ELECT/).
//   Sans BREVO_KEY, rien n'est envoye par mail (le reste fonctionne).
import webpush from 'npm:web-push@3.6.7';
import {createClient} from 'npm:@supabase/supabase-js@2.45.4';

// ---------- logique (sans acces reseau, testable) ----------
const TZ = 60; // Tunisie : UTC+1, sans heure d'\u00e9t\u00e9
function local(nowUtc) { const d = new Date(nowUtc.getTime() + TZ * 60000); return {date: d.toISOString().slice(0, 10), hm: d.toISOString().slice(11, 16), min: d.getUTCHours() * 60 + d.getUTCMinutes()}; }
const toMin = hm => { const m = /^(\d{1,2}):(\d{2})/.exec(hm || ''); return m ? +m[1] * 60 + +m[2] : null; };
const addDay = (s, n) => { const d = new Date(s + 'T00:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
function quiet(p, min) { const a = toMin(p.calmeDe), b = toMin(p.calmeA); if (a == null || b == null || a === b) return false; return a < b ? (min >= a && min < b) : (min >= a || min < b); }
// Rappels : codes "30m", "2h", "1j", "1s" (semaine), "1M" (mois), "1a" (an) ; ancien champ "rappel" en minutes accepte
function rapCodes(r, P) {
  let L = r && Array.isArray(r.rappels) && r.rappels.length ? r.rappels.slice() : r && r.rappel != null && r.rappel !== '' ? [+r.rappel && +r.rappel % 1440 === 0 ? +r.rappel / 1440 + 'j' : +r.rappel && +r.rappel % 60 === 0 ? +r.rappel / 60 + 'h' : (+r.rappel || 0) + 'm'] : ['def'];
  if (L.includes('def')) L = L.filter(x => x !== 'def').concat([(+(P || {}).rappel || 0) + 'm']);
  return [...new Set(L)].filter(c => /^[1-9]\d*[mhjsMa]$/.test(c));
}
function rapAt(date, heure, c) {
  const m = /^(\d+)([mhjsMa])$/.exec(c || ''); if (!m || !date) return null; const [y, mo, d] = date.split('-').map(Number), hm = /^(\d{1,2}):(\d{2})/.exec(heure || '') || [0, 8, 0], t = new Date(Date.UTC(y, mo - 1, d, +hm[1], +hm[2])), n = +m[1];
  if (m[2] === 'm') t.setUTCMinutes(t.getUTCMinutes() - n); else if (m[2] === 'h') t.setUTCHours(t.getUTCHours() - n); else if (m[2] === 'j') t.setUTCDate(t.getUTCDate() - n); else if (m[2] === 's') t.setUTCDate(t.getUTCDate() - 7 * n); else if (m[2] === 'M') t.setUTCMonth(t.getUTCMonth() - n); else t.setUTCFullYear(t.getUTCFullYear() - n);
  return t.getTime();
}
const rapJours = c => { const m = /^(\d+)([mhjsMa])$/.exec(c || ''); if (!m) return 1; const n = +m[1]; return ({m: 1, h: 1 + Math.ceil(n / 24), j: n + 1, s: 7 * n + 1, M: 31 * n + 1, a: 366 * n + 1})[m[2]]; };
const RAP_U = {m: ['min', 'min'], h: ['h', 'h'], j: ['jour', 'jours'], s: ['semaine', 'semaines'], M: ['mois', 'mois'], a: ['an', 'ans']};
const rapLbl = c => { const m = /^(\d+)([mhjsMa])$/.exec(c || ''); return m ? m[1] + ' ' + RAP_U[m[2]][+m[1] > 1 ? 1 : 0] : ''; };
const REP = {jour: 1, semaine: 1, mois: 1, an: 1};
// Dates d'un rendez-vous (repete ou non) entre d1 et d2, sans les jours retires de la serie
function rdvOcc(r, d1, d2) {
  if (!r || !r.date) return []; if (!REP[r.rep]) return r.date >= d1 && r.date <= d2 ? [r.date] : [];
  const out = [], fin = r.repFin && r.repFin < d2 ? r.repFin : d2, ex = new Set(r.exceptions || []), [y, m, d] = r.date.split('-').map(Number);
  const at = n => { if (r.rep === 'jour' || r.rep === 'semaine') return new Date(Date.UTC(y, m - 1, d + n * (r.rep === 'jour' ? 1 : 7))).toISOString().slice(0, 10); const mm = m - 1 + (r.rep === 'mois' ? n : 12 * n), yy = y + Math.floor(mm / 12), m2 = ((mm % 12) + 12) % 12, last = new Date(Date.UTC(yy, m2 + 1, 0)).getUTCDate(); return yy + '-' + String(m2 + 1).padStart(2, '0') + '-' + String(Math.min(d, last)).padStart(2, '0'); };
  let n0 = 0; if (d1 > r.date) { const j = Math.floor((Date.parse(d1) - Date.parse(r.date)) / 864e5); n0 = Math.max(0, r.rep === 'jour' ? j : r.rep === 'semaine' ? Math.floor(j / 7) : r.rep === 'mois' ? Math.floor(j / 31) - 1 : Math.floor(j / 366) - 1); }
  for (let n = n0, i = 0; i < 1500; n++, i++) { const x = at(n); if (x > fin) break; if (x >= d1 && !ex.has(x)) out.push(x); }
  return out;
}
const fdate = s => s.slice(8, 10) + '/' + s.slice(5, 7) + '/' + s.slice(0, 4);
function calc(D, nowUtc, pas = 5) {
  const L = local(nowUtc), now = nowUtc.getTime() + TZ * 60000, out = [], prefs = Object.fromEntries((D.agprefs || []).map(x => [x.id, x])), nomOf = Object.fromEntries((D.personnel || []).filter(p => p.uid).map(p => [p.uid, (p.nom || '').toLowerCase().trim()]));
  const users = [...new Set((D.pushsubs || []).map(s => s.uid))], demain = addDay(L.date, 1);
  for (const u of users) {
    const P = {notif: true, rappel: 30, resume: '07:30', calmeDe: '21:00', calmeA: '07:00', ...(prefs[u] || {})}; if (P.notif === false) continue;
    const items = [], auj = [];
    (D.rdv || []).forEach(r => { if (r.owner !== u && !(r.invites || []).includes(u)) return; const C = rapCodes(r, P), h = Math.max(1, ...C.map(rapJours));
      rdvOcc(r, addDay(L.date, -1), addDay(L.date, h)).forEach(dt => { const it = {k: 'rdv', id: r.id, date: dt, heure: r.heure, titre: r.titre, sous: [r.client, r.lieu].filter(Boolean).join(' \u00b7 '), C}; items.push(it); if (dt === L.date) auj.push(it); }); });
    (D.interventions || []).forEach(i => { if (i.statut === 'Annul\u00e9e' || !(i.techIds || []).includes(u) || !i.date || i.date < addDay(L.date, -1) || i.date > addDay(L.date, 2)) return; const it = {k: 'interv', id: i.id, date: i.date, heure: i.heure, titre: i.titre, sous: [i.client, i.lieu].filter(Boolean).join(' \u00b7 '), C: rapCodes(null, P)}; items.push(it); if (i.date === L.date) auj.push(it); });
    // Remarque 44 : rappel de pointage de sortie (9 h apres l'entree, puis a 21 h), meme pendant les heures calmes
    const pt = (((D.pointages || []).find(x => x.id === u) || {}).days || {})[L.date];
    if (pt && pt.d && !pt.f) { const st = toMin(pt.d), gaps = (pt.gaps || []).reduce((t, g) => t + Math.max(0, (toMin(g.d) || 0) - (toMin(g.f) || 0)), 0);
      // Remarque 46 : rappel 30 min apres la sortie prevue (horaires generaux ou personnels), sinon 9 h de travail apres l'entree (horaires libres)
      const r = (D.rh || []).find(x => x.id === u) || {}, S = (D.settings || []).find(x => x.id === 'company') || {}, dow = new Date(L.date + 'T12:00:00Z').getUTCDay(), src = r.horMode === 'perso' ? r : S, hf = r.horMode === 'libre' || dow === 0 ? null : toMin(dow === 6 ? src.hSorSam : src.hSor);
      const r1 = hf != null ? hf + 30 : st + 540 + gaps;
      if (st != null) for (const [k, at] of [['ps1', r1], ['ps2', 1260]]) if (at > L.min - pas && at <= L.min && !(k === 'ps1' && r1 >= 1260)) out.push({u, key: k + '_' + u + '_' + L.date, titre: 'Pointage de sortie', corps: 'Vous \u00eates toujours point\u00e9 depuis ' + pt.d + '. N\'oubliez pas de pointer votre sortie (heure r\u00e9elle \u00e0 confirmer).', url: './#dash'}); }
    const taches = (D.taches || []).filter(t => t.echeance === L.date && !['Termin\u00e9e', 'Faite'].includes(t.statut) && t.assigne && t.assigne.toLowerCase().trim() === nomOf[u]);
    if (!quiet(P, L.min)) {
      for (const it of items) for (const c of it.C) {
        const at = rapAt(it.date, it.heure, c); if (at == null || !(at > now - pas * 60000 && at <= now)) continue;
        const quand = it.date === L.date ? '' : it.date === demain ? ' (demain)' : ' le ' + fdate(it.date);
        out.push({u, key: 'r_' + u + '_' + it.k + '_' + it.id + '_' + it.date + (it.heure || '') + '_' + c, titre: (it.k === 'rdv' ? 'Rendez-vous' : 'Intervention') + quand + (it.heure ? ' \u00e0 ' + it.heure : ''), corps: it.titre + (it.sous ? ' \u00b7 ' + it.sous : '') + ' (rappel ' + rapLbl(c) + ' avant)'});
      }
      const rs = toMin(P.resume);
      if (rs != null && rs > L.min - pas && rs <= L.min && (auj.length || taches.length)) { auj.sort((a, b) => (a.heure || '').localeCompare(b.heure || '')); out.push({u, key: 'j_' + u + '_' + L.date, titre: 'Aujourd\'hui dans votre agenda', corps: [auj.length ? auj.length + ' rendez-vous / intervention(s)' + (auj[0].heure ? ', premier \u00e0 ' + auj[0].heure : '') : '', taches.length ? taches.length + ' t\u00e2che(s) \u00e0 \u00e9ch\u00e9ance' : ''].filter(Boolean).join(' \u00b7 ')}); }
    }
  }
  // Remarque 47 : les changements d'etat des listes de materiel passent maintenant par les notifications de suivi (remarque 81, collection notifs)
  const stf = Object.fromEntries((D.staff || []).map(x => [x.id, x])), isComp = u => { const x = stf[u] || {}; return x.role === 'comptoir' || (x.roles || []).includes('comptoir'); }, admins = (((D.settings || []).find(x => x.id === 'company') || {}).agAdmins || []).map(a => a.uid);
  // Remarque 68 : chaque lundi a 8 h, l'administrateur est prevenu que le resume de la semaine est pret
  { const dow = new Date(L.date + 'T00:00:00Z').getUTCDay(), adm = ((D.settings.find(x => x.id === 'company') || {}).agAdmins || []).map(x => x.uid).filter(Boolean);
    if (dow === 1 && L.min >= 480 && L.min < 480 + pas) for (const u of adm) out.push({u, key: 'lundi_' + u + '_' + L.date, titre: 'R\u00e9sum\u00e9 de la semaine', corps: 'Chiffre d\'affaires, encaissements, retards, tr\u00e9sorerie : ouvrez le tableau de bord.', url: './#dash'}); }
  // Remarque 69 : un client donne 1 ou 2 etoiles -> l'administrateur est prevenu tout de suite
  { const adm = ((D.settings.find(x => x.id === 'company') || {}).agAdmins || []).map(x => x.uid).filter(Boolean);
    for (const i of D.interventions || []) { const a = i.avisClient || {}; if (!a.note || +a.note > 2 || !a.le || nowUtc.getTime() - Date.parse(a.le) > 864e5) continue;
      for (const u of adm) out.push({u, key: 'avbas_' + i.id + '_' + u, titre: 'Client m\u00e9content : ' + a.note + '/5', corps: (i.client || '') + ' \u00b7 ' + (i.titre || '') + (a.commentaire ? ' \u00b7 ' + String(a.commentaire).slice(0, 80) : '') + ' : rappelez-le vite.', url: './#taches'}); } }
  // Remarque 60 : recu de paiement a envoyer au client par WhatsApp (telephone du magasin)
  for (const r of D.recus || []) {
    if (r.source !== 'interv' || /^Annul/.test(r.statut || '') || (r.envoi || {}).wa !== '\u00e0 envoyer' || !r.at || nowUtc.getTime() - Date.parse(r.at) > 864e5) continue;
    for (const u of users.filter(isComp)) out.push({u, key: 'rcw_' + r.id + '_' + u, titre: 'Re\u00e7u \u00e0 envoyer au client', corps: ((r.client || {}).nom || '') + ' \u00b7 ' + (+r.montant || 0).toFixed(3) + ' DT \u00b7 ' + (r.intervention || ''), url: './#recus'});
  }
  return out;
}
// Remarque 60 : contenu du mail du recu (HTML simple)
const escH = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'})[c]);
function mailRecu(r, S, url) {
  const chq = r.chq && r.chq.num ? ' n\u00b0 ' + escH(r.chq.num) + (r.chq.banque ? ' \u00b7 ' + escH(r.chq.banque) : '') : '', N = r.noms || {};
  return {subject: (S.raison || 'CASA-ELECT') + ' \u00b7 Re\u00e7u de paiement ' + r.numero,
    html: '<div style="font-family:Arial,sans-serif;max-width:560px;color:#0f172a"><h2 style="color:#13294b;margin:0 0 4px">' + escH(S.raison || 'CASA-ELECT') + '</h2><p style="color:#64748b;margin:0 0 16px">' + escH([S.adresse, S.tel].filter(Boolean).join(' \u00b7 ')) + '</p>' +
      '<p>Bonjour ' + escH((r.client || {}).nom || '') + ',</p><p>Nous vous remercions pour votre paiement. Voici votre <b>re\u00e7u de paiement n\u00b0 ' + escH(r.numero) + '</b> du ' + fdate(r.date || '') + ' :</p>' +
      '<table style="border-collapse:collapse;width:100%"><tr><td style="padding:6px;border:1px solid #e2e8f0">Montant re\u00e7u</td><td style="padding:6px;border:1px solid #e2e8f0"><b>' + (+r.montant || 0).toFixed(3) + ' DT</b></td></tr>' +
      '<tr><td style="padding:6px;border:1px solid #e2e8f0">Mode</td><td style="padding:6px;border:1px solid #e2e8f0">' + escH(r.mode) + chq + '</td></tr><tr><td style="padding:6px;border:1px solid #e2e8f0">Au titre de</td><td style="padding:6px;border:1px solid #e2e8f0">' + escH(r.intervention) + '</td></tr>' +
      (N.equipe ? '<tr><td style="padding:6px;border:1px solid #e2e8f0">R\u00e9alis\u00e9e par</td><td style="padding:6px;border:1px solid #e2e8f0">' + escH(N.equipe) + '</td></tr>' : '') + '</table>' +
      '<p style="margin:18px 0"><a href="' + escH(url) + '" style="background:#13294b;color:#fff;padding:10px 16px;border-radius:8px;text-decoration:none">Voir et t\u00e9l\u00e9charger le re\u00e7u (PDF)</a></p>' +
      '<p style="color:#64748b;font-size:12px">Ce re\u00e7u de paiement n\'est pas une facture. Le montant re\u00e7u sera d\u00e9duit de la facture des travaux.</p></div>'};
}

// ---------- appel ----------
Deno.serve(async req => {
  if (req.headers.get('x-casa-cle') !== Deno.env.get('CRON_SECRET')) return new Response('refus\u00e9', {status: 401});
  const sb = createClient(Deno.env.get('SUPABASE_URL'), Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'));
  webpush.setVapidDetails('mailto:contact@casa-elect.tn', Deno.env.get('VAPID_PUBLIC'), Deno.env.get('VAPID_PRIVATE'));
  // Audit 05/12 : on ne lit plus des collections entieres toutes les 5 minutes (trafic du forfait gratuit), seulement ce qui sert.
  const D = {}, L0 = local(new Date()), J = n => addDay(L0.date, n), hier = new Date(Date.now() - 864e5).toISOString();
  const lire = async (c, f) => { let q = sb.from('docs').select('id,data').eq('col', c); if (f) q = f(q); const {data, error} = await q; if (error) throw new Error(c + ' : ' + error.message); return data.map(r => ({id: r.id, ...r.data})); };
  const unir = (...L) => { const m = new Map(); L.flat().forEach(x => m.set(x.id, x)); return [...m.values()]; };
  try {
    for (const c of ['rdv', 'agprefs', 'pushsubs', 'personnel', 'pointages', 'rh', 'settings', 'staff']) D[c] = await lire(c);
    D.taches = await lire('taches', q => q.eq('data->>echeance', L0.date));
    D.interventions = unir(await lire('interventions', q => q.gte('data->>date', J(-1)).lte('data->>date', J(2))),
      await lire('interventions', q => q.eq('data->avisEnvoi->>mail', '\u00e0 envoyer')),
      await lire('interventions', q => q.gte('data->avisClient->>le', hier)));
    D.recus = unir(await lire('recus', q => q.eq('data->envoi->>wa', '\u00e0 envoyer')), await lire('recus', q => q.eq('data->envoi->>mail', '\u00e0 envoyer')));
    const besoinMail = D.recus.some(r => (r.envoi || {}).mail === '\u00e0 envoyer') || D.interventions.some(i => (i.avisEnvoi || {}).mail === '\u00e0 envoyer');
    D.clients = besoinMail ? (await lire('clients', q => q.not('data->>email', 'is', null).neq('data->>email', ''))).filter(c => c.email) : [];
  } catch (e) { return new Response(String(e.message || e), {status: 500}); }
  const envois = calc(D, new Date()); let n = 0;
  for (const e of envois) {
    const {data: deja} = await sb.from('docs').select('id').eq('col', 'pushlog').eq('id', e.key).maybeSingle(); if (deja) continue;
    for (const s of D.pushsubs.filter(x => x.uid === e.u)) {
      const msg = JSON.stringify({title: 'CASA-ELECT - ' + e.titre, body: e.corps, url: e.url || './#agenda'});
      try { await webpush.sendNotification(s.sub, msg); n++; }
      catch (x) { if (x.statusCode === 404 || x.statusCode === 410) await sb.from('docs').delete().eq('col', 'pushsubs').eq('id', s.id); }
    }
    await sb.from('docs').upsert({col: 'pushlog', id: e.key, data: {le: new Date().toISOString()}});
  }
  // Remarque 81 : notifications de suivi creees par l'application (collection notifs, push = false)
  { const {data: NT} = await sb.from('docs').select('id,data').eq('col', 'notifs').eq('data->>push', 'false').limit(300);
    const prefs = Object.fromEntries((D.agprefs || []).map(p => [p.id, p])), hm = new Date(Date.now() + 36e5).toISOString().slice(11, 16); /* heure de Tunis */
    for (const r of NT || []) { const x = r.data || {}, p = prefs[x.to] || {}, calme = p.calmeDe && p.calmeA && (p.calmeDe <= p.calmeA ? hm >= p.calmeDe && hm < p.calmeA : hm >= p.calmeDe || hm < p.calmeA);
      if (calme && Date.now() - Date.parse(x.at || 0) < 12 * 36e5) continue; /* heures calmes : envoyee a la fin */
      const off = p.notif === false || (p.notifOff || []).includes(x.cat) || x.lu || Date.now() - Date.parse(x.at || 0) > 24 * 36e5;
      if (!off) for (const s of D.pushsubs.filter(y => y.uid === x.to)) { try { await webpush.sendNotification(s.sub, JSON.stringify({title: 'CASA-ELECT - ' + (x.t || ''), body: x.b || '', url: x.url || './'})); n++; } catch (e) { if (e.statusCode === 404 || e.statusCode === 410) await sb.from('docs').delete().eq('col', 'pushsubs').eq('id', s.id); } }
      await sb.from('docs').update({data: {...x, push: true, pushLe: new Date().toISOString()}}).eq('col', 'notifs').eq('id', r.id); } }
  // Remarque 60 : mails des recus de paiement (si BREVO_KEY est defini)
  let mails = 0; const BK = Deno.env.get('BREVO_KEY'), EXP = Deno.env.get('MAIL_EXPEDITEUR'), SITE = (Deno.env.get('SITE_URL') || 'https://casa-elect.github.io/CASA-ELECT/').replace(/\/?$/, '/');
  if (BK && EXP) { const S = (D.settings.find(x => x.id === 'company') || {}), norm = t => String(t || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim();
    for (const r of D.recus.filter(x => x.source === 'interv' && x.lien && (x.envoi || {}).mail === '\u00e0 envoyer' && !/^Annul/.test(x.statut || ''))) {
      const c = D.clients.find(k => norm(k.nom) === norm((r.client || {}).nom)), to = c && c.email; if (!to) continue;
      const m = mailRecu(r, S, SITE + 'recu.html#k=' + r.lien);
      const res = await fetch('https://api.brevo.com/v3/smtp/email', {method: 'POST', headers: {'api-key': BK, 'Content-Type': 'application/json', accept: 'application/json'}, body: JSON.stringify({sender: {name: S.raison || 'CASA-ELECT', email: EXP}, to: [{email: to, name: c.nom}], subject: m.subject, htmlContent: m.html})});
      const {id, ...data} = r; data.envoi = {...(r.envoi || {}), mail: res.ok ? 'envoy\u00e9' : 'erreur', mailLe: new Date().toISOString(), ...(res.ok ? {} : {mailErr: (await res.text()).slice(0, 200)})};
      await sb.from('docs').update({data}).eq('col', 'recus').eq('id', id); if (res.ok) mails++;
    } }
  // Remarque 69 : mail de demande d'avis apres une intervention terminee
  if (BK && EXP) { const S = (D.settings.find(x => x.id === 'company') || {}), norm = t => String(t || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim();
    for (const i of D.interventions.filter(x => x.avisLien && x.statut === 'Termin\u00e9e' && (x.avisEnvoi || {}).mail === '\u00e0 envoyer' && !(x.avisClient || {}).note)) {
      const c = D.clients.find(k => norm(k.nom) === norm(i.client)), to = c && c.email; if (!to) continue; const url = SITE + 'avis.html#k=' + i.avisLien;
      const html = '<div style="font-family:Arial,sans-serif;max-width:560px;color:#0f172a"><h2 style="color:#13294b;margin:0 0 12px">' + escH(S.raison || 'CASA-ELECT') + '</h2><p>Bonjour ' + escH(i.client || '') + ',</p><p>Merci de nous avoir fait confiance pour <b>' + escH(i.titre || 'votre intervention') + '</b>. Votre avis nous aide \u00e0 progresser : il ne prend qu\'une minute.</p><p style="margin:18px 0"><a href="' + escH(url) + '" style="background:#13294b;color:#fff;padding:10px 16px;border-radius:8px;text-decoration:none">Donner mon avis (1 \u00e0 5 \u00e9toiles)</a></p></div>';
      const res = await fetch('https://api.brevo.com/v3/smtp/email', {method: 'POST', headers: {'api-key': BK, 'Content-Type': 'application/json', accept: 'application/json'}, body: JSON.stringify({sender: {name: S.raison || 'CASA-ELECT', email: EXP}, to: [{email: to, name: c.nom}], subject: (S.raison || 'CASA-ELECT') + ' \u00b7 Votre avis sur notre intervention', htmlContent: html})});
      const {id, ...data} = i; data.avisEnvoi = {...(i.avisEnvoi || {}), mail: res.ok ? 'envoy\u00e9' : 'erreur', mailLe: new Date().toISOString()};
      await sb.from('docs').update({data}).eq('col', 'interventions').eq('id', id); if (res.ok) mails++;
    } }
  await sb.from('docs').delete().eq('col', 'pushlog').lt('modifie_le', new Date(Date.now() - 3 * 864e5).toISOString());
  return new Response(JSON.stringify({envois: envois.length, notifications: n, mails}), {headers: {'Content-Type': 'application/json'}});
});
