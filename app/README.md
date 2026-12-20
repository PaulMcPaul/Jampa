# App Jampa (Flutter)

Una sola app per Android e browser, collegata a Supabase.

## Avvio
1. Installa Flutter: https://docs.flutter.dev/get-started/install
2. In questa cartella: `flutter pub get`
3. Nel browser: `flutter run -d chrome `
4. Su un telefono Android collegato: `flutter run `

## Cosa c'è
- `lib/schermate/home.dart`: homepage con carosello (sponsorizzati + ultimi prodotti).
- `lib/schermate/accesso.dart`: entra / registrati come negoziante o utente.
- `lib/schermate/negoziante.dart`: apri il negozio, prodotti con foto, invio promozioni con anteprima delle persone raggiunte, cassa con scanner QR.
- `lib/schermate/utente.dart`: promozioni ricevute con QR, "Portami al negozio" su Google Maps, punti e premi, preferenze.
- `lib/schermate/admin.dart`: elenco negozi, regalo crediti, sospensione.

- `lib/push.dart`: notifiche push con Firebase (serve `android/app/google-services.json`, vedi `NOTIFICHE_PUSH.md`).
- `lib/posizione.dart`: posizione anche in secondo piano, con comune, provincia e regione.

## Ancora da fare
- Pagamento vero dei pacchetti crediti (per ora li accredita l'amministratore).
- Mappa Google dei negozi vicini, profilo negozio con galleria foto, modifica prodotti.
