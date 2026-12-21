// Funzione "invia-push": manda le notifiche push di una promozione ai telefoni.
//
// La chiama l'app del negoziante subito dopo invia_promozione, con
// { "promozione": "<id>" }. Controlla che la promozione sia del negoziante
// che chiama (o che chiami un amministratore), la segna come inviata (una
// volta sola) e manda una push a ogni persona raggiunta che ha un telefono
// registrato.
//
// Segreto da impostare in Supabase (Edge Functions > Secrets):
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
  immagine?: string,
): Promise<'ok' | 'token_scaduto' | 'errore'> {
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
            ttl: '7200s', // dopo 2 ore la promozione "vicina" non ha più senso
            notification: { channel_id: 'promozioni', color: '#3D69AA', icon: 'ic_stat_jampa' },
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

// ---------------------------------------------------------------- Richiesta
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return risposta({ errore: 'Usa POST' }, 405)

  // Chi chiama?
  const jwt = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '')
  const { data: chi, error: erroreUtente } = await admin.auth.getUser(jwt)
  if (erroreUtente || !chi?.user) return risposta({ errore: 'Accesso richiesto' }, 401)

  let promozioneId: string | undefined
  try {
    promozioneId = (await req.json())?.promozione
  } catch (_) { /* corpo non valido */ }
  if (!promozioneId) return risposta({ errore: 'Manca la promozione' }, 400)

  const segreto = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  if (!segreto) return risposta({ errore: 'Manca il segreto FIREBASE_SERVICE_ACCOUNT' }, 500)
  let acc: AccountServizio
  try {
    acc = JSON.parse(segreto)
  } catch (_) {
    return risposta({ errore: 'FIREBASE_SERVICE_ACCOUNT non è un JSON valido' }, 500)
  }

  // La promozione è di chi chiama?
  const { data: promo } = await admin
    .from('promozioni')
    .select('id, titolo, testo, sconto, foto, annullata, push_inviata_il, negozi(nome, proprietario_id)')
    .eq('id', promozioneId)
    .maybeSingle()
  if (!promo) return risposta({ errore: 'Promozione non trovata' }, 404)
  // deno-lint-ignore no-explicit-any
  const negozio = promo.negozi as any
  if (negozio?.proprietario_id !== chi.user.id) {
    const { data: profilo } = await admin
      .from('profili').select('ruolo, sospeso').eq('id', chi.user.id).maybeSingle()
    if (profilo?.ruolo !== 'admin' || profilo?.sospeso) {
      return risposta({ errore: 'Promozione non tua' }, 403)
    }
  }
  if (promo.annullata) return risposta({ errore: 'Promozione annullata' }, 409)

  // Una volta sola: se due richieste arrivano insieme, passa solo la prima.
  const { data: presa } = await admin
    .from('promozioni')
    .update({ push_inviata_il: new Date().toISOString() })
    .eq('id', promo.id)
    .is('push_inviata_il', null)
    .select('id')
  if (!presa?.length) return risposta({ inviate: 0, nota: 'Push già inviate' })

  // A chi mandarla: le persone raggiunte che hanno un telefono registrato.
  const { data: notifiche } = await admin
    .from('notifiche').select('id, utente_id').eq('promozione_id', promo.id)
  const perUtente = new Map((notifiche ?? []).map((n) => [n.utente_id as string, n.id as string]))
  const utenti = [...perUtente.keys()]
  const telefoni: { utente_id: string; token_push: string }[] = []
  for (let i = 0; i < utenti.length; i += 200) {
    const { data } = await admin
      .from('preferenze_utente')
      .select('utente_id, token_push')
      .in('utente_id', utenti.slice(i, i + 200))
      .not('token_push', 'is', null)
    telefoni.push(...((data ?? []) as typeof telefoni))
  }

  const titolo = `${negozio?.nome ?? 'Jampa'}: ${promo.titolo}`
  const testo = [promo.sconto ? `-${promo.sconto}%` : null, promo.testo]
    .filter(Boolean).join(' · ') || 'Nuova promozione vicino a te'
  // Foto della promozione (se c'è): compare grande nella notifica
  const immagine = promo.foto
    ? admin.storage.from('foto').getPublicUrl(promo.foto as string).data.publicUrl
    : undefined

  let inviate = 0, fallite = 0
  const scaduti: string[] = []
  for (let i = 0; i < telefoni.length; i += 50) {
    const esiti = await Promise.all(telefoni.slice(i, i + 50).map((t) =>
      mandaPush(acc, t.token_push, titolo, testo, {
        promozione_id: promo.id,
        notifica_id: perUtente.get(t.utente_id) ?? '',
      }, immagine).catch((e) => {
        console.error(e)
        return 'errore' as const
      })
    ))
    esiti.forEach((e, j) => {
      if (e === 'ok') inviate++
      else fallite++
      if (e === 'token_scaduto') scaduti.push(telefoni[i + j].utente_id)
    })
  }
  // Telefoni che non esistono più: togliamo il token, così non riproviamo.
  if (scaduti.length) {
    await admin.from('preferenze_utente').update({ token_push: null }).in('utente_id', scaduti)
  }

  return risposta({ inviate, fallite, senza_telefono: utenti.length - telefoni.length })
})
