# Email di Jampa (conferma account e password dimenticata): come attivarle

Oggi (22 dicembre 2026) in Supabase la conferma email è spenta: chi si registra entra subito e non riceve nessuna mail.
Il servizio email incluso in Supabase scrive solo ai membri del tuo progetto, quindi per i clienti serve un mittente nostro.

Segui i passi in ordine. La conferma si accende per ultima: se la accendi prima, chi si registra resta bloccato.
Le password le scrivi solo in Supabase, mai in chat.

## Strada A: Gmail dedicata (gratis, senza dominio)
Limite di Gmail: circa 500 mail al giorno.

1. Crea una Gmail nuova solo per Jampa. Non usare quella personale.
2. In quell'account attiva la **verifica in due passaggi**: https://myaccount.google.com/security
3. Apri https://myaccount.google.com/apppasswords, scrivi "Jampa" e premi **Crea**. Google mostra 16 lettere: è la "password per le app". Copiala.
4. Vai al capitolo "In Supabase" con questi dati:
   - Host: `smtp.gmail.com`
   - Port: `465`
   - Username: l'indirizzo Gmail nuovo
   - Password: le 16 lettere, senza spazi
   - Sender email: lo stesso indirizzo Gmail

## Strada B: dominio tuo + Resend (consigliata per il lancio)
Resend gratis: 100 mail al giorno, 3.000 al mese. Senza dominio scrive solo a te.

1. Registra il dominio (per esempio da Aruba, Register.it o OVHcloud). Il sito ti dice subito se il nome è libero.
2. Crea un account su https://resend.com, poi **Domains > Add domain** e scrivi il dominio.
3. Resend mostra alcune righe DNS: copiale nel pannello DNS di chi ti ha venduto il dominio e aspetta che risulti "Verified".
4. In Resend: **API Keys > Create API key**, permesso "Sending access". Copiala.
5. Vai al capitolo "In Supabase" con questi dati:
   - Host: `smtp.resend.com`
   - Port: `465`
   - Username: `resend`
   - Password: la API key
   - Sender email: `noreply@iltuodominio.it`

## In Supabase (per tutte e due le strade)
1. **Indirizzo del sito**: https://supabase.com/dashboard/project/kfvcgajuvbuzcmzjwdll/auth/url-configuration
   In **Site URL** metti l'indirizzo del sito su Netlify (https://....netlify.app) e salva. È la pagina che si apre dopo il clic nella mail.
2. **Mittente**: https://supabase.com/dashboard/project/kfvcgajuvbuzcmzjwdll/auth/smtp
   Accendi **Enable custom SMTP**, inserisci i dati della strada scelta, **Sender name**: `Jampa`. Salva.
3. **Testo della mail**: https://supabase.com/dashboard/project/kfvcgajuvbuzcmzjwdll/auth/templates
   Apri **Confirm sign up** e incolla oggetto e testo della "Mail 1" qui sotto. Salva.
   Apri **Reset password** e incolla oggetto e testo della "Mail 2". Salva. Senza questo passo "Password dimenticata" non funziona, perché l'app chiede il codice che c'è in questa mail.
4. **Accendi la conferma**: https://supabase.com/dashboard/project/kfvcgajuvbuzcmzjwdll/auth/providers
   Apri **Email**, accendi **Confirm email**. Salva.
5. **Prova**: registrati dal sito con un indirizzo che non hai mai usato su Jampa. Guarda anche nello spam. Clicca il tasto nella mail, poi entra.
   Poi esci, premi **Password dimenticata?** e cambia la password con il codice che ricevi.
   Se la mail di conferma non arriva, spegni di nuovo **Confirm email** finché non è sistemato, così nessuno resta bloccato.

Con il mittente nostro Supabase parte da 30 mail all'ora. Per il lancio si alza in **Authentication > Rate Limits**.
Gli account già creati restano validi: non devono confermare nulla.

### Mail 1, conferma account: oggetto
```
Conferma la tua email per Jampa
```

### Mail 1: testo
```html
<div style="font-family:Arial,sans-serif;max-width:480px;margin:0 auto;color:#222">
  <h2 style="color:#3d69aa">Benvenuto su Jampa</h2>
  <p>Per attivare il tuo account conferma questo indirizzo email.</p>
  <p style="margin:28px 0">
    <a href="{{ .ConfirmationURL }}" style="background:#3d69aa;color:#ffffff;padding:12px 24px;border-radius:6px;text-decoration:none">Conferma email</a>
  </p>
  <p>Poi torna su Jampa, dal sito o dall'app, ed entra con email e password.</p>
  <p style="font-size:13px;color:#666">Se non ti sei registrato tu, ignora questa mail.</p>
</div>
```

### Mail 2, password dimenticata: oggetto
```
Il codice per la tua nuova password Jampa
```

### Mail 2: testo
```html
<div style="font-family:Arial,sans-serif;max-width:480px;margin:0 auto;color:#222">
  <h2 style="color:#3d69aa">Nuova password</h2>
  <p>Scrivi questo codice in Jampa, nella pagina "Password dimenticata", e scegli la nuova password.</p>
  <p style="font-size:28px;font-weight:bold;letter-spacing:4px;margin:28px 0">{{ .Token }}</p>
  <p>Il codice vale una volta sola e scade dopo poco.</p>
  <p style="font-size:13px;color:#666">Se non hai chiesto tu di cambiare la password, ignora questa mail: resta quella di prima.</p>
</div>
```
