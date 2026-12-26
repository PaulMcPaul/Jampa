# Jampa: database e app

- `supabase/01_schema.sql`: tutto il database (tabelle, regole di sicurezza, funzioni, spazio foto). Si può rilanciare senza perdere dati.
- `supabase/03_controllo.sql`: controlla che sia tutto a posto (ogni riga: trovate = attese).
- `supabase/02_nomina_admin.sql`: per diventare amministratore.
- `supabase/04_cambia_ruolo.sql`: cambia il ruolo di un account creato dal pannello di Supabase.
- `supabase/05_push.sql` e `supabase/functions/invia-push/`: notifiche push. Passi da fare in `NOTIFICHE_PUSH.md`.
- `supabase/06_miglioramenti.sql`: foto nel carosello e nelle promozioni, storico promozioni, negozi vicini (21 dic 2026). Già dentro `01_schema.sql`: basta lanciare uno dei due.
- `supabase/07_admin.sql`: pannello amministratore completo (crediti e punti a valore libero, elenchi, eliminazione account, foto). Già dentro `01_schema.sql`.
- `supabase/08_pagamenti.sql`, `supabase/functions/crea-pagamento/` e `supabase/functions/stripe-webhook/`: pagamento dei crediti con Stripe. Passi da fare in `PAGAMENTI.md`. Lo SQL è già dentro `01_schema.sql`.
- `supabase/09_permessi_server.sql`: permessi per le funzioni del server. Già dentro `01_schema.sql`.
- `supabase/11_play_store.sql`: regole di Google Play (posizione ad app chiusa, termini accettati, segnalazioni, blocco negozi). Già dentro `01_schema.sql`. Il file 10 non va rilanciato dopo l'11.
- `supabase/12_promo_graduale.sql`: promozioni «sul momento» e «a tempo», con tetto di notifiche. Va lanciato dopo l'11 (che poi non va più rilanciato). Già dentro `01_schema.sql`.
- `supabase/13_foto_premi.sql`: foto dei premi, caricate dal pannello amministratore. Già dentro `01_schema.sql`.
- `supabase/14_elimina_foto.sql`: le foto eliminate da negozianti e clienti spariscono anche dallo spazio foto. Già dentro `01_schema.sql`.
- `EMAIL.md`: mail di conferma account e password dimenticata, passi da fare in Supabase.
- APK e versione web non sono nel repository: si compilano da `app/` (vedi `app/README.md`).
- `app/`: l'app Flutter (Android + browser). Istruzioni in `app/README.md`.

## Mappa e indirizzi nel sito
Nell'app Android si usano Google Maps e la ricerca indirizzi del telefono. Nel sito, per la posizione del negozio e per la mappa dei negozi vicini (si carica solo se si preme «Mappa»), si usano i servizi pubblici gratuiti di OpenStreetMap, che hanno delle regole:
- ricerca indirizzi (Nominatim, https://operations.osmfoundation.org/policies/nominatim/): al massimo 1 richiesta al secondo sommando tutti i visitatori, niente suggerimenti mentre si scrive, niente ricerche in blocco;
- mappa (https://operations.osmfoundation.org/policies/tiles/): scritta "© OpenStreetMap contributors" sempre visibile, niente scaricamenti in blocco.

Vanno bene per il lancio, ma non danno garanzie a un servizio commerciale e possono bloccare l'accesso. Se i negozi diventano tanti serve un fornitore a pagamento: gli indirizzi si cambiano con `NOMINATIM_URL` e `MAPPA_WEB_URL` (vedi `app/lib/config.dart`).

## Come incollare lo SQL in Supabase
1. Apri https://supabase.com/dashboard ed entra nel progetto Jampa.
2. Nel menu a sinistra clicca **SQL Editor**, poi **New query**.
3. Apri `01_schema.sql`, copia tutto il testo e incollalo nella pagina.
4. Premi **Run** (in basso a destra). Deve comparire "Success. No rows returned".
   Se Supabase avvisa di "operazioni distruttive" o RLS, conferma: è normale.
5. Registrati dall'app con la tua email, poi in una nuova query incolla `02_nomina_admin.sql`, metti la tua email e premi **Run**.

Lo schema si può rilanciare quando lo aggiorno: non cancella i dati e non duplica nulla.

## La chiave da darmi
In **Project Settings > API Keys** copia la **Publishable key** (inizia con `sb_publishable_`), oppure nella scheda "Legacy" la chiave **anon public**.
Non serve e non va mai condivisa la chiave **secret / service_role**.

## Regole di sicurezza in breve
- Crediti e punti si cambiano solo tramite le funzioni del database (inviare una promozione, scansionare un QR, aprire una notifica): nessuno può scriverseli da solo.
- La posizione dell'utente la vede solo lui; ai negozi arriva solo il numero di persone vicine.
- Il saldo crediti di un negozio lo vede solo il proprietario.
- Il codice QR di una promozione lo vede solo il cliente che l'ha ricevuta. Non si registra se la promozione è scaduta o annullata, o se il negozio è sospeso.
- Nessuno può registrarsi come amministratore: si nomina dall'editor SQL.
- Le foto si leggono da tutti, ma ognuno carica solo nella sua cartella.

## Come creare un negoziante
- Modo normale: dall'app tocca **Negoziante** > **Registrati**. L'account nasce già negoziante.
- Dal pannello di Supabase (Authentication > Users > Add user) l'account nasce sempre **utente**. Poi cambialo dall'app (Accesso amministratore > Account) oppure con `04_cambia_ruolo.sql`. Le preferenze si sistemano da sole.

## Privacy e passaggi (versione 1.5.0)

- Lancia `supabase/10_privacy_passaggi.sql` nell'editor SQL (è anche dentro `01_schema.sql`): deve dire "tutto a posto".
- Età minima e versione dell'informativa sono in `app/lib/config.dart` (`etaMinima`, 18 anni per tutti dalla 1.6.1, e `informativaVersione`). Cambiando la versione, a tutti viene chiesto di accettarla di nuovo.
- L'informativa del sito sta in `app/web/privacy/index.html` e si apre su https://jampa.it/privacy. È provvisoria: i dati del titolare sono ancora xxx.
- La posizione si cancella quando il cliente spegne «Ricevi notifiche» e comunque dopo 24 ore senza aggiornamenti.
- I passaggi vicino ai negozi sono solo numeri per giorno e distanza (500 m, 1 km, 3 km): non si salva chi è passato.

## Google Play, segnalazioni e sospensioni (versione 1.6.1)

- **Prima** di installare l'app o caricare il sito nuovi lancia `supabase/11_play_store.sql` nell'editor SQL: deve dire "tutto a posto". Senza, non si riesce a entrare.
- Con l'app chiusa la posizione arriva circa ogni 15 minuti, solo se il cliente sceglie «Consenti sempre» (`PosizioneSfondo.kt`). La notifica fissa non c'è più: Google Play non la ammette per cercare i negozi vicini.
- «Segnala» è nella pagina del negozio, sui prodotti e nelle promozioni; le segnalazioni si leggono in Accesso amministratore > Segnalazioni. «Blocca negozio» ferma le sue promozioni per quel cliente.
- Ogni segnalazione manda una notifica ai telefoni su cui è entrato un amministratore (tabella `telefoni_admin`, funzione `invia-push` con "Verify JWT" spento). Le segnalazioni chiuse restano nello Storico per 24 mesi, anche se il negozio viene eliminato.
- Sospendendo un negozio o un account si scrive il motivo: il negoziante lo legge nella sua pagina e riceve una mail da noreply@jampa.it. Servono i segreti `RESEND_API_KEY` ed `EMAIL_ASSISTENZA` (dove arrivano le risposte).
- Termini d'uso in `app/web/termini/index.html` (https://jampa.it/termini), versione in `app/lib/config.dart` (`terminiVersione`): cambiandola, a tutti viene chiesto di accettarli di nuovo.
- Pagina per eliminare l'account chiesta da Google: https://jampa.it/elimina-account.
- File per Google Play: `flutter build appbundle --release` (con `android/key.properties` e la firma).

## Promozioni sul momento e a tempo (versione 1.7.0)
- **Prima** del sito e dell'app nuovi lancia `supabase/11_play_store.sql` e poi `supabase/12_promo_graduale.sql`; ripubblica anche la funzione `invia-push`.
- **Sul momento**: parte subito, una volta, verso tutti quelli in zona (raggio, comune, provincia, regione, tutta Italia). Scala i crediti delle persone raggiunte.
- **A tempo**: arriva a chi si trova o passa entro il raggio (200 m - 3 km), una volta a persona, fino al tetto scelto o alla data «Valida fino al». Il tetto si scala subito come riserva; quello che avanza torna nel saldo alla scadenza o se la promozione viene annullata.
- La consegna parte a ogni posizione salvata (`_salva_posizione`): il database crea la notifica e sveglia `invia-push` con l'estensione `pg_net`. L'indirizzo della funzione è scritto in `_sveglia_push()`: va cambiato se cambia il progetto Supabase.
- Una promozione scaduta si chiude quando il negoziante apre la sua pagina o quando arriva una posizione qualsiasi.
