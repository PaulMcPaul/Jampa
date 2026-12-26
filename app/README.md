# App Jampa (Flutter)

Una sola app per Android e browser, collegata a Supabase.

## Avvio
1. Installa Flutter: https://docs.flutter.dev/get-started/install
2. In questa cartella: `flutter pub get`
3. Nel browser: `flutter run -d chrome `
4. Su un telefono Android collegato: `flutter run `

## Cosa c'è
- `lib/schermate/home.dart`: homepage con carosello (sponsorizzati + ultimi prodotti). Il logo è `assets/logo-jampa.png`, ricavato da `assets/logo-jampa.svg` (vettoriale, resta nitido a ogni misura).
- `lib/schermate/accesso.dart`: entra / registrati come negoziante o utente.
- `lib/schermate/password.dart`: password dimenticata, con codice via mail (vedi `EMAIL.md`).
- `lib/schermate/negoziante.dart`: apri il negozio, prodotti con foto, invio promozioni con anteprima delle persone raggiunte, cassa con scanner QR.
- `lib/schermate/crediti.dart`: saldo, movimenti e acquisto dei crediti con Stripe (si compra solo dal sito, vedi `PAGAMENTI.md`).
- `lib/schermate/utente.dart`: promozioni ricevute con QR, "Portami al negozio" su Google Maps, punti con storico e premi, preferenze.
- `lib/schermate/admin.dart`: elenco negozi, regalo crediti, sospensione, regole e premi con foto.

- `lib/schermate/mappa.dart`: mappa dei negozi vicini (Google Maps su Android, OpenStreetMap nel sito) e spostamento del segnaposto del negozio. Il segnaposto Jampa è `assets/segnaposto-jampa.png`, disegnato da `assets/segnaposto-jampa.svg`.
- `lib/push.dart`: notifiche push con Firebase (serve `android/app/google-services.json`, vedi `NOTIFICHE_PUSH.md`).
- `lib/posizione.dart`: posizione anche in secondo piano, con comune, provincia e regione.

## Mappa Google e firma (solo Android)
`android/key.properties` (mai nel repository) contiene `MAPS_API_KEY=...` e i dati della firma
(`storeFile`, `storePassword`, `keyAlias`, `keyPassword`). La chiave è di tipo "Maps SDK for Android",
limitata al pacchetto `it.jampa.jampa` e all'impronta SHA-1 della firma.
