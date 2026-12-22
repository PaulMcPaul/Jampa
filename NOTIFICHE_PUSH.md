# Notifiche push: cosa fare (una volta sola)

Servono 4 passi, circa 15 minuti. Nessuna chiave segreta va scritta in chat:
quella segreta la incolli tu direttamente in Supabase.

## 1. Crea il progetto Firebase
1. Apri https://console.firebase.google.com ed entra con il tuo account Google.
2. Clicca **Crea un progetto** (o **Inizia con un progetto Firebase**), chiamalo `Jampa`.
   Google Analytics non serve: puoi disattivarlo. Clicca **Crea progetto**.
3. Nella pagina del progetto clicca l'icona **Android** (o **Aggiungi app > Android**).
4. In **Nome pacchetto Android** scrivi esattamente: `it.jampa.jampa`
   Nickname: `Jampa`. Clicca **Registra app**.
5. Clicca **Scarica google-services.json**. Gli altri passi della procedura
   guidata (Gradle, SDK) li ho già fatti io: clicca **Avanti** fino alla fine.
6. **Mandami il file `google-services.json` in chat.** Non è segreto: contiene
   solo gli identificativi pubblici dell'app, che finiscono comunque dentro l'APK.

## 2. Dai a Supabase il permesso di mandare le push (chiave segreta)
1. In Firebase clicca l'ingranaggio in alto a sinistra > **Impostazioni progetto**
   > scheda **Account di servizio**.
2. Clicca **Genera nuova chiave privata** > **Genera chiave**: si scarica un file `.json`.
   **Questo è segreto: non mandarlo in chat.**
3. Apri il file con Blocco note (tasto destro > Apri con > Blocco note),
   premi Ctrl+A e Ctrl+C per copiare tutto.
4. Apri https://supabase.com/dashboard/project/kfvcgajuvbuzcmzjwdll/functions/secrets
5. In **Key** scrivi `FIREBASE_SERVICE_ACCOUNT`, in **Value** incolla (Ctrl+V). Clicca **Save**.
6. Ora puoi cancellare il file `.json` dal computer (svuota anche il cestino).

## 3. Aggiorna il database
1. In Supabase apri **SQL Editor** > **New query**.
2. Incolla il contenuto di `supabase/05_push.sql` e premi **Run**.
   (In alternativa puoi rilanciare tutto `01_schema.sql`: lo contiene già.)

## 4. Pubblica la funzione che manda le push
1. In Supabase apri **Edge Functions** > **Deploy a new function** > **Via Editor**.
2. Come nome della funzione scrivi esattamente: `invia-push`
3. Cancella il codice di esempio e incolla tutto il contenuto di
   `supabase/functions/invia-push/index.ts`.
4. Clicca **Deploy function** e aspetta il messaggio di conferma.
   Dalla versione 1.6.1 spegni "Verify JWT" (o "Enforce JWT"): si può segnalare
   un negozio anche senza account. Chi chiama per promozioni e sospensioni lo
   controlla la funzione stessa.

Fatto questo, ti preparo l'APK con il tuo `google-services.json`.

## Come funziona
- L'utente apre l'app: Android chiede il permesso per notifiche e posizione.
  Il telefono si registra e il suo "indirizzo push" finisce in `preferenze_utente.token_push`.
- Con l'app aperta o in secondo piano, la posizione si aggiorna quando ci si sposta
  di 100 m e comunque ogni 20 minuti, insieme a comune, provincia (sigla, es. VA)
  e regione. Android mostra una piccola notifica fissa "Jampa è attiva": è
  obbligatoria per usare la posizione in secondo piano. Se l'utente chiude
  l'app dal multitasking, la posizione si ferma finché non la riapre.
- Il negoziante invia una promozione: il database sceglie le persone (come prima),
  poi l'app chiama la funzione `invia-push`, che manda la notifica a ogni telefono,
  anche ad app chiusa. Ogni promozione manda le push una volta sola.
- Con le promozioni «a tempo» (dalla 1.7.0) è il database a chiamare `invia-push`,
  quando un cliente entra nel raggio. Serve l'estensione `pg_net`, che accende
  `supabase/12_promo_graduale.sql`.
- Se l'utente spegne "Ricevi notifiche" nel Profilo, la posizione smette di
  aggiornarsi. Se esce dall'account, il telefono non riceve più le sue promozioni.
- Nella versione web (browser) le push non ci sono: arrivano solo sull'app Android.
