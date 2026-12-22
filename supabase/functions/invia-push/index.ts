// Funzione "invia-push": manda le notifiche push di una promozione ai telefoni.
//
// La chiama l'app del negoziante subito dopo invia_promozione, con
// { "promozione": "<id>" }. Controlla che la promozione sia del negoziante
// che chiama (o che chiami un amministratore) e manda una push, una volta sola,
// a ogni persona raggiunta che ha un telefono registrato.
//
// La chiama anche il database (vedi supabase/12_promo_graduale.sql) con
// { "in_attesa": true }, quando una promozione in corso raggiunge chi passa.
//
// La chiama anche chi usa il tasto «Segnala», con { "segnalazione": "<id>" }:
// avvisa gli amministratori, una volta sola per segnalazione. Si può segnalare
// anche senza account, quindi in Supabase "Verify JWT" va SPENTO: per le
// promozioni chi chiama lo controlla comunque questa funzione.
//
// La chiama anche l'amministratore quando sospende un negozio o un account, con
// { "sospensione": { "tabella": "negozi" | "profili", "id": "<id>" } }: manda al
// titolare una mail standard con il motivo.
//
// Segreti da impostare in Supabase (Edge Functions > Secrets):
//   RESEND_API_KEY = chiave di Resend con permesso "Sending access".
//   EMAIL_ASSISTENZA = indirizzo dove arrivano le risposte a quella mail.
//   FIREBASE_SERVICE_ACCOUNT = tutto il contenuto del file .json della
//   "chiave dell'account di servizio" scaricato da Firebase.

import { createClient } from 'npm:@supabase/supabase-js@2'

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const risposta = (corpo: unknown, stato = 200) =>
  new Response(JSON.stringify(corpo), {
    status: stato,
    headers: { ...cors, 'Content-Type': 'application/json' },
  })

function chiaveSegreta(): string {
  const nuove = Deno.env.get('SUPABASE_SECRET_KEYS')
  if (nuove) {
    try {
      const k = JSON.parse(nuove)
      if (k?.default) return k.default
    } catch (_) { /* si passa alla vecchia chiave */ }
  }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
}

const admin = createClient(Deno.env.get('SUPABASE_URL')!, chiaveSegreta(), {
  auth: { persistSession: false, autoRefreshToken: false },
})

// ---------------------------------------------------------------- Firebase
type AccountServizio = { client_email: string; private_key: string; project_id: string }

let accessoFirebase: { token: string; scade: number } | null = null

function base64url(dati: Uint8Array | string): string {
  const byte = typeof dati === 'string' ? new TextEncoder().encode(dati) : dati
  let s = ''
  for (const b of byte) s += String.fromCharCode(b)
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

/** Token OAuth per l'API di Firebase Cloud Messaging (dura un'ora). */
async function tokenFirebase(acc: AccountServizio): Promise<string> {
  const ora = Math.floor(Date.now() / 1000)
  if (accessoFirebase && accessoFirebase.scade > ora + 60) return accessoFirebase.token

  const pem = acc.private_key
    .replace(/-----(BEGIN|END) PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '')
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0))
  const chiave = await crypto.subtle.importKey(
    'pkcs8',
    der,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  )
  const testa = base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
  const dati = base64url(JSON.stringify({
    iss: acc.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: ora,
    exp: ora + 3600,
  }))
  const firma = new Uint8Array(
    await crypto.subtle.sign('RSASSA-PKCS1-v1_5', chiave, new TextEncoder().encode(`${testa}.${dati}`)),
  )
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${testa}.${dati}.${base64url(firma)}`,
    }),
  })
  const j = await r.json()
  if (!r.ok) throw new Error(`Accesso a Firebase non riuscito: ${JSON.stringify(j)}`)
  accessoFirebase = { token: j.access_token, scade: ora + (j.expires_in ?? 3600) }
  return j.access_token
}

/** Manda una push. Restituisce 'ok', 'token_scaduto' o 'errore'. */
async function mandaPush(
  acc: AccountServizio,
  token: string,
  titolo: string,
  testo: string,
  dati: Record<string, string>,
  opzioni: { immagine?: string; canale?: string; durata?: string } = {},
): Promise<'ok' | 'token_scaduto' | 'errore'> {
  // dopo 2 ore la promozione "vicina" non ha più senso
  const { immagine, canale = 'promozioni', durata = '7200s' } = opzioni
  const r = await fetch(
    `https://fcm.googleapis.com/v1/projects/${acc.project_id}/messages:send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${await tokenFirebase(acc)}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        message: {
          token,
          notification: { title: titolo, body: testo, ...(immagine ? { image: immagine } : {}) },
          data: dati,
          android: {
            priority: 'HIGH',
            ttl: durata,
            notification: { channel_id: canale, color: '#3D69AA', icon: 'ic_stat_jampa' },
          },
        },
      }),
    },
  )
  if (r.ok) return 'ok'
  const errore = await r.text()
  if (r.status === 404 || errore.includes('UNREGISTERED') ||
      (r.status === 400 && errore.includes('registration token'))) {
    return 'token_scaduto'
  }
  console.error('Push non inviata', r.status, errore)
  return 'errore'
}

/** Avvisa gli amministratori di una segnalazione appena arrivata. */
async function avvisaAdmin(acc: AccountServizio, id: string): Promise<Response> {
  // Una volta sola: chi richiama con lo stesso id non fa ripartire nulla.
  const { data: presa, error } = await admin
    .from('segnalazioni')
    .update({ push_inviata_il: new Date().toISOString() })
    .eq('id', id)
    .is('push_inviata_il', null)
    .select('negozio_nome, motivo')
  if (error) return risposta({ errore: 'Segnalazione non valida' }, 400)
  if (!presa?.length) return risposta({ inviate: 0 })

  const { data: telefoni } = await admin
    .from('telefoni_admin')
    .select('token, profili!inner(ruolo, sospeso)')
    .eq('profili.ruolo', 'admin')
    .eq('profili.sospeso', false)
  let inviate = 0
  await Promise.all((telefoni ?? []).map(async (t) => {
    const esito = await mandaPush(
      acc,
      t.token,
      'Nuova segnalazione',
      `${presa[0].negozio_nome}: ${presa[0].motivo}`,
      { tipo: 'segnalazione', segnalazione_id: id },
      { canale: 'segnalazioni', durata: '259200s' }, // 3 giorni
    ).catch((e) => {
      console.error(e)
      return 'errore' as const
    })
    if (esito === 'ok') inviate++
    if (esito === 'token_scaduto') await admin.from('telefoni_admin').delete().eq('token', t.token)
  }))
  return risposta({ inviate })
}

type PushInAttesa = {
  notifica: string
  utente: string
  token: string | null
  promozione: string
  titolo: string
  testo: string | null
  sconto: number | null
  foto: string | null
  negozio: string
}

/** Manda le push in attesa (di una promozione o di tutte). prendi_push() dà
 *  ogni notifica una volta sola, anche se arrivano due richieste insieme. */
async function mandaInAttesa(acc: AccountServizio, promozione?: string) {
  let inviate = 0, fallite = 0, senzaTelefono = 0
  const scaduti: string[] = []
  while (true) {
    const { data, error } = await admin.rpc('prendi_push', { p_promozione: promozione ?? null })
    if (error) {
      console.error('prendi_push', error)
      break
    }
    const lista = (data ?? []) as PushInAttesa[]
    if (!lista.length) break
    const conTelefono = lista.filter((p) => p.token)
    senzaTelefono += lista.length - conTelefono.length

    for (let i = 0; i < conTelefono.length; i += 50) {
      const gruppo = conTelefono.slice(i, i + 50)
      const esiti = await Promise.all(gruppo.map((p) =>
        mandaPush(
          acc,
          p.token!,
          `${p.negozio}: ${p.titolo}`,
          [p.sconto ? `-${p.sconto}%` : null, p.testo].filter(Boolean).join(' · ') ||
            'Nuova promozione vicino a te',
          { promozione_id: p.promozione, notifica_id: p.notifica },
          // Foto della promozione (se c'è): compare grande nella notifica
          { immagine: p.foto ? admin.storage.from('foto').getPublicUrl(p.foto).data.publicUrl : undefined },
        ).catch((e) => {
          console.error(e)
          return 'errore' as const
        })
      ))
      esiti.forEach((e, j) => {
        if (e === 'ok') inviate++
        else fallite++
        if (e === 'token_scaduto') scaduti.push(gruppo[j].utente)
      })
    }
  }
  // Telefoni che non esistono più: togliamo il token, così non riproviamo.
  if (scaduti.length) {
    await admin.from('preferenze_utente').update({ token_push: null }).in('utente_id', scaduti)
  }
  return { inviate, fallite, senza_telefono: senzaTelefono }
}

/** Mail standard a chi viene sospeso. Solo per l'amministratore. */
async function mailSospensione(req: Request, tabella: unknown, id: unknown): Promise<Response> {
  const chi = await chiChiama(req)
  if (!chi) return risposta({ errore: 'Accesso richiesto' }, 401)
  if (!await eAdmin(chi)) return risposta({ errore: "Solo l'amministratore" }, 403)
  if ((tabella !== 'negozi' && tabella !== 'profili') || typeof id !== 'string') {
    return risposta({ errore: 'Richiesta non valida' }, 400)
  }

  const { data: s } = await admin.from(tabella)
    .select(tabella === 'negozi'
      ? 'nome, sospeso, motivo_sospensione, profili!proprietario_id(email)'
      : 'nome, email, sospeso, motivo_sospensione')
    .eq('id', id).maybeSingle()
  // deno-lint-ignore no-explicit-any
  const riga = s as any
  const a = tabella === 'negozi' ? riga?.profili?.email : riga?.email
  if (!riga?.sospeso || !a) return risposta({ errore: 'Non è sospeso' }, 409)

  const chiave = Deno.env.get('RESEND_API_KEY')
  if (!chiave) return risposta({ errore: 'Manca il segreto RESEND_API_KEY' }, 500)
  const assistenza = Deno.env.get('EMAIL_ASSISTENZA')

  const cosa = tabella === 'negozi' ? `il tuo negozio «${riga.nome}»` : 'il tuo account'
  const testo = [
    'Ciao,',
    `abbiamo sospeso ${cosa} su Jampa.`,
    `Motivo: ${riga.motivo_sospensione ?? 'violazione dei termini d\'uso'}`,
    tabella === 'negozi'
      ? 'Finché è sospeso, il negozio non è visibile ai clienti, non può inviare promozioni e non può ' +
        'comprare crediti. Prodotti, foto e saldo dei crediti restano salvati.'
      : 'Finché è sospeso, non puoi entrare in Jampa. I tuoi dati restano salvati.',
    'Se pensi che sia un errore, ' + (assistenza
      ? `rispondi a questa email o scrivi all'assistenza Jampa: ${assistenza}.`
      : "scrivi all'assistenza Jampa: trovi i contatti nell'articolo A1 dei termini.") +
      ' Riesaminiamo la decisione e, se abbiamo sbagliato, la annulliamo.',
    "Le regole sono negli articoli A7 e C10 dei termini d'uso: https://jampa.it/termini",
    'Jampa',
  ].join('\n\n')

  const r = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${chiave}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: 'Jampa <noreply@jampa.it>',
      to: a,
      ...(assistenza ? { reply_to: assistenza } : {}),
      subject: tabella === 'negozi' ? 'Il tuo negozio su Jampa è sospeso' : 'Il tuo account Jampa è sospeso',
      text: testo,
    }),
  })
  if (!r.ok) {
    console.error('Mail non inviata', r.status, await r.text())
    return risposta({ errore: 'Mail non inviata' }, 502)
  }
  return risposta({ inviata: true })
}

/** Id dell'account che chiama, o null se non c'è un accesso valido. */
async function chiChiama(req: Request): Promise<string | null> {
  const jwt = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '')
  const { data, error } = await admin.auth.getUser(jwt)
  return error ? null : data?.user?.id ?? null
}

async function eAdmin(id: string): Promise<boolean> {
  const { data } = await admin.from('profili').select('ruolo, sospeso').eq('id', id).maybeSingle()
  return data?.ruolo === 'admin' && !data.sospeso
}

// ---------------------------------------------------------------- Richiesta
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return risposta({ errore: 'Usa POST' }, 405)

  let promozioneId: string | undefined
  let segnalazioneId: string | undefined
  let inAttesa = false
  let sospensione: { tabella?: unknown; id?: unknown } | undefined
  try {
    const corpo = await req.json()
    promozioneId = corpo?.promozione
    segnalazioneId = corpo?.segnalazione
    inAttesa = corpo?.in_attesa === true
    sospensione = corpo?.sospensione
  } catch (_) { /* corpo non valido */ }

  if (sospensione) return await mailSospensione(req, sospensione.tabella, sospensione.id)

  const segreto = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  if (!segreto) return risposta({ errore: 'Manca il segreto FIREBASE_SERVICE_ACCOUNT' }, 500)
  let acc: AccountServizio
  try {
    acc = JSON.parse(segreto)
  } catch (_) {
    return risposta({ errore: 'FIREBASE_SERVICE_ACCOUNT non è un JSON valido' }, 500)
  }

  if (typeof segnalazioneId === 'string') return await avvisaAdmin(acc, segnalazioneId)

  // Il database, quando qualcuno passa vicino a un negozio. Non serve sapere chi
  // chiama: partono solo le push già decise dal database, una volta sola.
  if (inAttesa) return risposta(await mandaInAttesa(acc))

  // Per le promozioni: chi chiama?
  const chi = await chiChiama(req)
  if (!chi) return risposta({ errore: 'Accesso richiesto' }, 401)
  if (!promozioneId) return risposta({ errore: 'Manca la promozione' }, 400)

  // La promozione è di chi chiama?
  const { data: promo } = await admin
    .from('promozioni')
    .select('id, annullata, negozi(proprietario_id)')
    .eq('id', promozioneId)
    .maybeSingle()
  if (!promo) return risposta({ errore: 'Promozione non trovata' }, 404)
  // deno-lint-ignore no-explicit-any
  if ((promo.negozi as any)?.proprietario_id !== chi && !await eAdmin(chi)) {
    return risposta({ errore: 'Promozione non tua' }, 403)
  }
  if (promo.annullata) return risposta({ errore: 'Promozione annullata' }, 409)

  return risposta(await mandaInAttesa(acc, promo.id))
})
