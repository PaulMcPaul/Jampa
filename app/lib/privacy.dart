import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'config.dart';
import 'main.dart';
import 'posizione.dart';
import 'push.dart';

/// Apre l'informativa privacy nel browser.
Future<void> apriInformativa(BuildContext context) async {
  try {
    await launchUrl(
      Uri.parse(informativaUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (e) {
    if (context.mounted) avviso(context, 'Informativa non raggiungibile: $e');
  }
}

/// Apre i termini d'uso nel browser.
Future<void> apriTermini(BuildContext context) async {
  try {
    await launchUrl(
      Uri.parse(terminiUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (e) {
    if (context.mounted) avviso(context, 'Termini non raggiungibili: $e');
  }
}

/// Gli articoli che il negoziante approva a parte (artt. 1341-1342 c.c.).
const articoliNegozianti =
    'Approvo in modo specifico gli articoli C5 (rimborsi dei crediti), C10 '
    '(sospensione e chiusura), C11 (rimborso dei costi), D2 (responsabilità) '
    'e D3 (modifiche) dei termini';

/// Avviso che Google Play chiede PRIMA del permesso di posizione.
/// Se non c'è nessun permesso da chiedere non mostra nulla. Restituisce true
/// se si può procedere a chiedere il permesso e seguire la posizione.
Future<bool> avvisoPosizione(
  BuildContext context, {
  bool insisti = false,
}) async {
  var concessa = false;
  var sempre = false;
  try {
    final permesso = await Geolocator.checkPermission();
    concessa =
        permesso == LocationPermission.always ||
        permesso == LocationPermission.whileInUse;
    sempre = await Posizione.daProporreSempre(insisti: insisti);
    if (concessa && !sempre) return true;
  } catch (_) {
    // Se non si riesce a sapere, mostriamo comunque l'avviso.
  }
  if (!context.mounted) return false;
  const telefono =
      'Jampa raccoglie la posizione del telefono per mandarti le promozioni '
      'dei negozi vicino a te, anche quando l\'app è chiusa o non la stai '
      'usando. Le promozioni sono messaggi pubblicitari dei negozi.';
  const browser =
      'Per mandarti le promozioni dei negozi vicino a te, Jampa usa la '
      'posizione del dispositivo mentre questa pagina è aperta. Le promozioni '
      'sono messaggi pubblicitari dei negozi.';
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.location_on),
      title: const Text('Jampa usa la tua posizione'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(kIsWeb ? browser : telefono),
            const SizedBox(height: 12),
            if (sempre) ...[
              const Text(
                'Per riceverle con l\'app chiusa, scegli «Consenti sempre» '
                'nella pagina che si apre. Con «Solo mentre usi l\'app» le '
                'ricevi solo se hai aperto Jampa da poco.',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
            ],
            const Text(
              'Salviamo solo la tua ultima posizione, per al massimo 24 ore, e '
              'non la mostriamo ai negozi. Puoi fermarla quando vuoi dal '
              'Profilo.',
            ),
            TextButton(
              onPressed: () => apriInformativa(ctx),
              child: const Text('Leggi l\'informativa privacy'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Non ora'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Continua'),
        ),
      ],
    ),
  );
  if (ok == true) return true;
  // Con il permesso "mentre usi l'app" già dato, si continua con quello.
  if (sempre && concessa) await Posizione.nonProporreSempre();
  return concessa;
}

/// Al primo accesso con un'informativa o termini nuovi chiede di accettarli.
/// Restituisce false se la persona non accetta (allora si esce dall'account).
Future<bool> controllaDocumenti(
  BuildContext context,
  String ruolo, {
  required String? informativa,
  required String? termini,
}) async {
  final serveInformativa = informativa != informativaVersione;
  final serveTermini = termini != terminiVersione;
  if (ruolo == 'admin' || (!serveInformativa && !serveTermini)) return true;
  final negoziante = ruolo == 'negoziante';
  var letta = !serveInformativa;
  var accettati = !serveTermini;
  var articoli = !serveTermini || !negoziante;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, aggiorna) {
        Widget casella(String testo, bool valore, void Function(bool) cambia) =>
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: valore,
              onChanged: (v) => aggiorna(() => cambia(v == true)),
              title: Text(testo),
            );
        return AlertDialog(
          title: const Text('Novità su privacy e termini'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Per continuare a usare Jampa leggi i documenti aggiornati '
                  'e conferma.',
                ),
                if (serveInformativa) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Jampa ora è riservata a chi ha almeno $etaMinima anni. '
                    'Se non li hai, non puoi più usarla: puoi eliminare '
                    'l\'account qui sotto.',
                  ),
                  TextButton(
                    onPressed: () => apriInformativa(ctx),
                    child: const Text('Leggi l\'informativa privacy'),
                  ),
                  casella(
                    'Ho almeno $etaMinima anni e ho letto l\'informativa privacy',
                    letta,
                    (v) => letta = v,
                  ),
                ],
                if (serveTermini) ...[
                  TextButton(
                    onPressed: () => apriTermini(ctx),
                    child: const Text('Leggi i termini d\'uso'),
                  ),
                  casella(
                    'Accetto i termini d\'uso',
                    accettati,
                    (v) => accettati = v,
                  ),
                  if (negoziante)
                    casella(articoliNegozianti, articoli, (v) => articoli = v),
                ],
                TextButton(
                  onPressed: () => Navigator.of(ctx).push(
                    MaterialPageRoute(builder: (_) => const PrivacyPage()),
                  ),
                  child: const Text('Non accetto: elimina l\'account'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Esci'),
            ),
            FilledButton(
              onPressed: letta && accettati && articoli
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Continua'),
            ),
          ],
        );
      },
    ),
  );
  if (ok != true) return false;
  if (serveInformativa) {
    await db.rpc(
      'accetta_informativa',
      params: {'p_versione': informativaVersione},
    );
  }
  if (serveTermini) {
    await db.rpc('accetta_termini', params: {'p_versione': terminiVersione});
  }
  return true;
}

/// Pulsante nella barra in alto: apre "Privacy e account".
class PrivacyButton extends StatelessWidget {
  const PrivacyButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Privacy e account',
    icon: const Icon(Icons.privacy_tip_outlined),
    onPressed: () =>
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const PrivacyPage())),
  );
}

/// Informativa, diritti ed eliminazione dell'account.
class PrivacyPage extends StatefulWidget {
  const PrivacyPage({super.key});

  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  bool _attendi = false;

  Future<void> _elimina() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminare l\'account?'),
        content: const Text(
          'Cancelleremo il tuo profilo, le foto, la posizione, le preferenze, '
          'i punti e lo storico delle promozioni. Se hai un negozio, '
          'spariscono anche il negozio, i prodotti, le promozioni e i crediti '
          'non usati. Le ricevute dei pagamenti restano conservate per legge. '
          'Questa operazione non si può annullare.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _attendi = true);
    final navigatore = Navigator.of(context);
    try {
      final foto = [
        for (final f in await db.rpc('mie_foto') as List) f as String,
      ];
      for (var i = 0; i < foto.length; i += 100) {
        await db.storage
            .from('foto')
            .remove(foto.sublist(i, (i + 100).clamp(0, foto.length)));
      }
      await Posizione.ferma();
      await Push.cancella();
      await db.rpc('elimina_mio_account');
      try {
        await db.auth.signOut();
      } catch (_) {
        // L'account non esiste più: basta togliere la sessione dal telefono.
      }
      avvisoGlobale('Account eliminato');
      if (navigatore.mounted) navigatore.popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) {
        setState(() => _attendi = false);
        avviso(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy e account')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: const Text('Informativa privacy'),
          subtitle: const Text('Quali dati usiamo, perché e per quanto tempo'),
          onTap: () => apriInformativa(context),
        ),
        ListTile(
          leading: const Icon(Icons.gavel_outlined),
          title: const Text('Termini d\'uso'),
          subtitle: const Text('Le regole per clienti e negozianti'),
          onTap: () => apriTermini(context),
        ),
        const ListTile(
          leading: Icon(Icons.location_off_outlined),
          title: Text('Posizione e notifiche'),
          subtitle: Text(
            'Se hai un account cliente, le spegni dal Profilo con «Ricevi '
            'notifiche». Spegnendole cancelliamo subito la posizione salvata.',
          ),
        ),
        const ListTile(
          leading: Icon(Icons.mail_outline),
          title: Text('I tuoi diritti'),
          subtitle: Text(
            'Per avere copia dei tuoi dati, correggerli o fare altre '
            'richieste scrivi all\'indirizzo indicato nell\'informativa.',
          ),
        ),
        const Divider(height: 32),
        ListTile(
          leading: const Icon(Icons.delete_forever, color: Colors.red),
          title: const Text(
            'Elimina account',
            style: TextStyle(color: Colors.red),
          ),
          subtitle: const Text('Cancella l\'account e tutti i suoi dati'),
          enabled: !_attendi,
          onTap: _elimina,
        ),
        if (_attendi) const LinearProgressIndicator(),
      ],
    ),
  );
}
