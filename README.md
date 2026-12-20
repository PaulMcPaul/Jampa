# Jampa

Portale per negozianti: inseriscono i loro prodotti e mandano promozioni ai clienti vicini che hanno l'app Jampa.

- `app/`: app Flutter (Android + browser), collegata a Supabase. Istruzioni in `app/README.md`.
- `supabase/`: script SQL del database (schema, controllo, nomina admin, cambio ruolo).
- `prototipo/`: prototipo web del portale (un solo file HTML, dati salvati nel browser).
- `LEGGIMI.md`: come installare il database su Supabase e regole di sicurezza.

APK e versione web compilata non sono nel repository: si rigenerano con `flutter build apk` e `flutter build web` dalla cartella `app/`.
