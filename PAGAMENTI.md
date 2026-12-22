# Attivare i pagamenti dei crediti (Stripe)

Si parte in **modalità di prova**: carte finte, nessun soldo vero. Per andare in
produzione basta poi cambiare due chiavi (vedi in fondo).

**Le chiavi segrete (`sk_...` e `whsec_...`) non vanno mai mandate in chat né
messe nel codice: vanno solo nei Secrets di Supabase.**

## 1. Crea l'account Stripe
1. Vai su https://dashboard.stripe.com/register e registrati con email e password.
2. Se chiede di attivare l'account con i dati dell'attività, per ora salta: per le prove non serve.
3. Controlla di essere nell'ambiente di prova (in alto compare "Sandbox" o "Modalità di test").

## 2. Metti la chiave di Stripe in Supabase
1. In Stripe apri https://dashboard.stripe.com/test/apikeys e copia la **Chiave segreta** (inizia con `sk_test_`).
2. Apri https://supabase.com/dashboard/project/kfvcgajuvbuzcmzjwdll/functions/secrets
3. In **Key** scrivi `STRIPE_SECRET_KEY`, in **Value** incolla la chiave. Clicca **Save**.

## 3. Aggiorna il database
1. In Supabase apri **SQL Editor** > **New query**.
2. Incolla il contenuto di `supabase/08_pagamenti.sql` e premi **Run**.
3. Fai lo stesso con `supabase/09_permessi_server.sql`: deve comparire "tutto a posto".

## 4. Pubblica le due funzioni
In Supabase: **Edge Functions** > **Deploy a new function** > **Via Editor**. Da fare due volte:

| Nome esatto | Codice da incollare | Verify JWT |
|---|---|---|
| `crea-pagamento` | `supabase/functions/crea-pagamento/index.ts` | lascia com'è (come per `invia-push`) |
| `stripe-webhook` | `supabase/functions/stripe-webhook/index.ts` | **SPENTO** |

**Il nome va scritto prima di premere Deploy.** Supabase propone un nome a caso e l'indirizzo della
funzione resta quello anche se la rinomini dopo. Nell'elenco delle funzioni controlla che gli indirizzi
finiscano con `/crea-pagamento` e `/stripe-webhook`; se no, creane una nuova col nome giusto.

Per spegnerlo: apri la funzione `stripe-webhook`, vai nelle sue impostazioni
(**Settings** o **Details**), disattiva **Verify JWT** e salva. Se resta acceso, le conferme
di Stripe vengono rifiutate e i crediti non arrivano.

## 5. Fai in modo che Stripe avvisi Jampa
1. In Stripe, sempre in prova, apri https://dashboard.stripe.com/test/webhooks
2. Clicca **Crea una destinazione evento** (o **Aggiungi destinazione**) e scegli **Il tuo account**.
3. Come formato scegli **Snapshot** (non "Thin").
4. Seleziona questi quattro eventi:
   - `checkout.session.completed`
   - `checkout.session.async_payment_succeeded`
   - `checkout.session.async_payment_failed`
   - `checkout.session.expired`
5. Continua, scegli **Endpoint webhook** e come indirizzo incolla:
   `https://kfvcgajuvbuzcmzjwdll.supabase.co/functions/v1/stripe-webhook`
6. Creato il webhook, mostra il **Segreto di firma** (inizia con `whsec_`) e copialo.
7. Nei Secrets di Supabase (stessa pagina del punto 2) aggiungi `STRIPE_WEBHOOK_SECRET` con quel valore.

## 6. Prova
1. Carica su Netlify il nuovo `jampa-web.zip`.
2. Entra come negoziante, scheda **Crediti**, tocca **Compra**.
3. Paga con la carta finta `4242 4242 4242 4242`, una scadenza futura e un CVC qualsiasi.
4. Torni sul sito e in pochi secondi il saldo aumenta. Nei movimenti l'acquisto è segnato "(prova)".

## Come funziona
- Prezzi e pacchetti sono quelli della tabella `pacchetti_crediti`.
- I crediti si aggiungono solo quando Stripe conferma l'incasso, e una volta sola per pagamento.
- Gli acquisti stanno nella tabella `pagamenti`; il negoziante vede solo i suoi.
- Al pagamento Stripe chiede indirizzo, partita IVA (facoltativa) e codice SDI o PEC (facoltativo):
  li trovi nel pagamento, su Stripe. **Stripe non manda la fattura elettronica allo SDI.**
- Si compra solo dal sito. Nell'app Android si vedono saldo e movimenti: per vendere crediti
  dentro l'app, o mettere un link al sito per comprarli, Google Play chiede di aderire ai suoi programmi
  e trattiene una commissione (dal 30 giugno 2026 in Europa: 10% sul primo milione di dollari l'anno, più 5%
  se si usa il pagamento di Google). Dettagli: https://support.google.com/googleplay/android-developer/answer/16954621
- I rimborsi si fanno da Stripe; i crediti si tolgono a mano dal pannello amministratore.

## Andare in produzione (quando deciderai)
1. In Stripe completa l'attivazione dell'account (dati dell'attività e IBAN).
2. Rifai il punto 5 in modalità reale: nasce un nuovo segreto `whsec_`.
3. In Supabase sostituisci `STRIPE_SECRET_KEY` (ora `sk_live_...`) e `STRIPE_WEBHOOK_SECRET`.
4. Togli dal pannello amministratore i crediti comprati per prova.
