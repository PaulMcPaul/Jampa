# Email di Jampa (conferma account e password dimenticata): come attivarle

Oggi (22 dicembre 2026) in Supabase la conferma email è spenta: chi si registra entra subito e non riceve nessuna mail.
Il servizio email incluso in Supabase scrive solo ai membri del tuo progetto, quindi per i clienti serve un mittente nostro.

Segui i passi in ordine. La conferma si accende per ultima: se la accendi prima, chi si registra resta bloccato.
Le password le scrivi solo in Supabase, mai in chat.

## Mittente: noreply@jampa.it con Resend
Le mail partono da `noreply@jampa.it` tramite Resend, gratis fino a 100 mail al giorno e 3.000 al mese. Il dominio jampa.it è su OVHcloud.

### 1. Resend
1. Crea un account su https://resend.com
2. Apri https://resend.com/domains, premi **Add domain** e scrivi `jampa.it`. Come regione scegli quella europea (Ireland, eu-west-1).
3. Resend mostra una tabella di righe DNS. Lascia la pagina aperta.

### 2. DNS su OVHcloud
Se il dominio è appena stato comprato, può servire un po' perché OVHcloud lo attivi e compaia la zona DNS.

1. Nello Spazio Cliente OVHcloud apri **Web Cloud > Domini > jampa.it** e poi la scheda **Zona DNS**.
2. Premi **Aggiungi una voce** e crea queste righe. I valori copiali da Resend con il tasto copia, perché sulla pagina sono accorciati con `[...]`: quelli qui sotto servono solo per riconoscerli.

| Tipo | Sottodominio | Destinazione |
|---|---|---|
| TXT | `resend._domainkey` | testo lungo che inizia con `p=` |
| CNAME | `rsend` | inizia con `rsend-eu` e finisce con `mta.net.` |
| CNAME | `send` | inizia con `send.for` e finisce con `mta.net.` |
| TXT | `_dmarc` | `v=DMARC1; p=none;` (consigliata) |

Attenzione:
- Nel campo **Sottodominio** scrivi solo la parte prima di `.jampa.it`: OVHcloud aggiunge il resto da solo.
- La destinazione delle due righe CNAME deve finire con un punto (`...mta.net.`). Resend non lo mostra: aggiungilo tu, altrimenti OVHcloud ci attacca in fondo jampa.it e la verifica non riesce.
- Non cancellare le righe che trovi già. Se Resend propone anche una riga per ricevere posta (Receiving), saltala.

3. Torna su Resend e premi **Verify DNS records**. Quando il dominio risulta **Verified** puoi andare avanti. Di solito basta poco, ma possono volerci fino a 24 ore.

### 3. Chiave
In https://resend.com/api-keys premi **Create API key**, nome `Supabase`, permesso **Sending access**. Copiala: si vede una volta sola e va incollata solo in Supabase.

## In Supabase
1. **Indirizzo del sito**: https://supabase.com/dashboard/project/kfvcgajuvbuzcmzjwdll/auth/url-configuration
   In **Site URL** metti l'indirizzo del sito su Netlify (https://....netlify.app) e salva. Quando il sito passerà su jampa.it, andrà cambiato anche qui. È la pagina che si apre dopo il clic nella mail.
2. **Mittente**: https://supabase.com/dashboard/project/kfvcgajuvbuzcmzjwdll/auth/smtp
   Accendi **Enable custom SMTP** e scrivi:
   - Sender email: `noreply@jampa.it`
   - Sender name: `Jampa`
   - Host: `smtp.resend.com`
   - Port: `465`
   - Username: `resend`
   - Password: la chiave di Resend

   Salva.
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
