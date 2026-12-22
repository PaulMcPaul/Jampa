// Funzione "crea-pagamento": apre la pagina di pagamento di Stripe per un
// pacchetto di crediti.
//
// La chiama il sito quando il negoziante tocca "Compra", con
// { "negozio": "<id>", "pacchetto": <id>, "ritorno": "<indirizzo del sito>" }.
// Prezzo e crediti si leggono dal database, mai da quello che manda il browser.
// I crediti NON si danno qui: li dà stripe-webhook quando Stripe conferma l'incasso.
//
// Segreto da impostare in Supabase (Edge Functions > Secrets):
//   STRIPE_SECRET_KEY = chiave segreta di Stripe (sk_test_... per le prove)

import { createClient } from 'npm:@supabase/supabase-js@2'
import Stripe from 'npm:stripe@23.4.0'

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

/** Indirizzo a cui Stripe rimanda dopo il pagamento, con ?pagamento=<esito>. */
function indirizzoRitorno(ritorno: unknown, esito: 'ok' | 'annullato'): string | null {
  try {
    const u = new URL(String(ritorno))
    const locale = u.hostname === 'localhost' || u.hostname === '127.0.0.1'
    if (u.protocol !== 'https:' && !(locale && u.protocol === 'http:')) return null
    u.search = `?pagamento=${esito}`
    u.hash = ''
    return u.toString()
  } catch (_) {
    return null
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return risposta({ errore: 'Usa POST' }, 405)

  const chiave = Deno.env.get('STRIPE_SECRET_KEY')?.trim()
  if (!chiave) return risposta({ errore: 'I pagamenti non sono ancora attivi' }, 503)

  // Chi chiama?
  const jwt = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '')
  const { data: chi, error: erroreUtente } = await admin.auth.getUser(jwt)
  if (erroreUtente || !chi?.user) return risposta({ errore: 'Accesso richiesto' }, 401)

  let corpo: { negozio?: string; pacchetto?: number; ritorno?: string } = {}
  try {
    corpo = (await req.json()) ?? {}
  } catch (_) { /* corpo non valido */ }
  const successo = indirizzoRitorno(corpo.ritorno, 'ok')
  const annullo = indirizzoRitorno(corpo.ritorno, 'annullato')
  if (!corpo.negozio || !corpo.pacchetto || !successo || !annullo) {
    return risposta({ errore: 'Richiesta non valida' }, 400)
  }

  const { data: negozio, error: erroreNegozio } = await admin
    .from('negozi').select('id, nome, sospeso, proprietario_id').eq('id', corpo.negozio).maybeSingle()
  if (erroreNegozio) {
    console.error('Negozio non letto', erroreNegozio)
    return risposta({ errore: `Negozio non letto (${erroreNegozio.code})` }, 500)
  }
  if (!negozio) return risposta({ errore: 'Negozio non trovato' }, 404)
  if (negozio.proprietario_id !== chi.user.id) {
    // Succede se in un'altra scheda del browser si entra con un altro account.
    return risposta({ errore: 'Sei entrato con un altro account: esci e rientra come negoziante' }, 403)
  }
  if (negozio.sospeso) return risposta({ errore: 'Negozio sospeso: scrivi all\'assistenza Jampa' }, 403)

  const { data: pacchetto } = await admin
    .from('pacchetti_crediti').select('id, nome, crediti, prezzo_eur')
    .eq('id', corpo.pacchetto).eq('attivo', true).maybeSingle()
  if (!pacchetto) return risposta({ errore: 'Pacchetto non disponibile' }, 404)

  // Prima il rigo nel database, poi la pagina di Stripe: così la conferma
  // di Stripe trova sempre l'acquisto a cui si riferisce.
  const { data: pagamento, error: erroreRigo } = await admin
    .from('pagamenti')
    .insert({
      negozio_id: negozio.id,
      pacchetto_id: pacchetto.id,
      crediti: pacchetto.crediti,
      euro: pacchetto.prezzo_eur,
    })
    .select('id').single()
  if (erroreRigo) {
    console.error(erroreRigo)
    return risposta({ errore: 'Pagamento non avviato, riprova' }, 500)
  }

  try {
    const stripe = new Stripe(chiave, { httpClient: Stripe.createFetchHttpClient() })
    const sessione = await stripe.checkout.sessions.create({
      mode: 'payment',
      // Sugli account nuovi Stripe può attivare da solo "Managed Payments" (vende lui
      // al posto nostro, 3,5% in più): rifiuta i prodotti senza codice fiscale
      // e la raccolta della partita IVA. Qui non lo usiamo.
      managed_payments: { enabled: false },
      locale: 'it',
      client_reference_id: pagamento.id,
      metadata: { pagamento: pagamento.id },
      payment_intent_data: {
        metadata: { pagamento: pagamento.id, negozio: negozio.id },
        description: `Jampa: ${pacchetto.crediti} crediti per ${negozio.nome}`,
      },
      customer_email: chi.user.email,
      line_items: [{
        quantity: 1,
        price_data: {
          currency: 'eur',
          unit_amount: Math.round(Number(pacchetto.prezzo_eur) * 100),
          product_data: {
            name: `Jampa ${pacchetto.nome}: ${pacchetto.crediti} crediti`,
          },
        },
      }],
      // Dati che servono per fare la fattura al negoziante
      billing_address_collection: 'required',
      tax_id_collection: { enabled: true },
      customer_creation: 'always',
      custom_fields: [{
        key: 'sdi',
        type: 'text',
        label: { type: 'custom', custom: 'Codice SDI o PEC (per la fattura)' },
        optional: true,
      }],
      success_url: successo,
      cancel_url: annullo,
    }, { idempotencyKey: pagamento.id })

    await admin.from('pagamenti').update({ stripe_sessione: sessione.id }).eq('id', pagamento.id)
    return risposta({ url: sessione.url })
  } catch (e) {
    console.error('Stripe', e)
    await admin.from('pagamenti').update({ stato: 'annullato' }).eq('id', pagamento.id)
    if (e instanceof Stripe.errors.StripeConnectionError) {
      return risposta({ errore: 'Stripe non risponde, riprova tra poco' }, 502)
    }
    // Stripe ha risposto ma ha rifiutato: il motivo completo è nei Logs della funzione.
    const motivo = e instanceof Stripe.errors.StripeError ? e.code ?? e.type : 'errore interno'
    return risposta({ errore: `Pagamento non avviato (${motivo})` }, 502)
  }
})
