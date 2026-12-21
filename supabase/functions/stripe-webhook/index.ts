// Funzione "stripe-webhook": riceve da Stripe la conferma dei pagamenti e
// accredita i crediti al negozio (una volta sola per pagamento).
//
// La chiama Stripe, non l'app: in Supabase "Verify JWT" va SPENTO per questa
// funzione. La sicurezza la dà la firma di Stripe, controllata qui sotto.
//
// Segreti da impostare in Supabase (Edge Functions > Secrets):
//   STRIPE_SECRET_KEY     = la stessa di crea-pagamento
//   STRIPE_WEBHOOK_SECRET = "Signing secret" del webhook (whsec_...)
//
// Eventi da attivare in Stripe:
//   checkout.session.completed, checkout.session.async_payment_succeeded,
//   checkout.session.async_payment_failed, checkout.session.expired

import { createClient } from 'npm:@supabase/supabase-js@2'
import Stripe from 'npm:stripe@23.4.0'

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

const verificatore = Stripe.createSubtleCryptoProvider()

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('Usa POST', { status: 405 })

  const chiave = Deno.env.get('STRIPE_SECRET_KEY')?.trim()
  const segreto = Deno.env.get('STRIPE_WEBHOOK_SECRET')?.trim()
  if (!chiave || !segreto) return new Response('Mancano i segreti di Stripe', { status: 500 })

  // Viene davvero da Stripe?
  const stripe = new Stripe(chiave, { httpClient: Stripe.createFetchHttpClient() })
  let evento: Stripe.Event
  try {
    evento = await stripe.webhooks.constructEventAsync(
      await req.text(),
      req.headers.get('Stripe-Signature') ?? '',
      segreto,
      undefined,
      verificatore,
    )
  } catch (e) {
    console.error('Firma non valida', e instanceof Error ? e.message : e)
    return new Response('Firma non valida', { status: 400 })
  }

  switch (evento.type) {
    case 'checkout.session.completed':
    case 'checkout.session.async_payment_succeeded': {
      const s = evento.data.object
      const id = s.metadata?.pagamento
      // Con alcuni metodi (es. addebito in conto) i soldi arrivano dopo:
      // si aspetta async_payment_succeeded.
      if (!id || s.payment_status !== 'paid') break
      const { data, error } = await admin.rpc('accredita_pagamento', {
        p_id: id,
        p_stripe_pagamento: typeof s.payment_intent === 'string' ? s.payment_intent : s.payment_intent?.id ?? null,
        p_reale: evento.livemode,
      })
      if (error) {
        // Con un errore 500 Stripe riprova da solo più tardi.
        console.error('Accredito non riuscito', id, error)
        return new Response('Accredito non riuscito', { status: 500 })
      }
      console.log('Pagamento', id, data)
      break
    }
    case 'checkout.session.async_payment_failed':
    case 'checkout.session.expired': {
      const id = evento.data.object.metadata?.pagamento
      if (!id) break
      const { error } = await admin.from('pagamenti')
        .update({ stato: 'annullato' }).eq('id', id).eq('stato', 'in_attesa')
      if (error) return new Response('Aggiornamento non riuscito', { status: 500 })
      break
    }
  }
  return new Response(JSON.stringify({ ricevuto: true }), {
    headers: { 'Content-Type': 'application/json' },
  })
})
