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

/// Avviso che Google Play chiede PRIMA del permesso di posizione.
/// Se il permesso c'è già non mostra nulla. Restituisce true se si può
/// procedere a chiedere il permesso e seguire la posizione.
Future<bool> avvisoPosizione(BuildContext context) async {
  try {
    final permesso = await Geolocator.checkPermission();
    if (permesso == LocationPermission.always ||
        permesso == LocationPermission.whileInUse) {
      return true;
    }
  } catch (_) {
    // Se non si riesce a sapere, mostriamo comunque l'avviso.
  }
  if (!context.mounted) return false;
  const telefono =
      'Per mandarti le promozioni dei negozi vicino a te, Jampa raccoglie la '
      'posizione del telefono anche quando l\'app è chiusa o non la stai '
      'usando. Finché è attiva vedrai la notifica fissa «Jampa è attiva».';
  const browser =
      'Per mandarti le promozioni dei negozi vicino a te, Jampa usa la '
      'posizione del dispositivo mentre questa pagina è aperta.';
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.location_on),
      title: const Text('Jampa usa la tua posizione'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(kIsWeb ? browser : telefono),
          const SizedBox(height: 12),
          const Text(
            'Salviamo solo la tua ultima posizione, per al massimo 24 ore, e '
            'non la mostriamo ai negozi. Puoi fermarla quando vuoi dal Profilo.',
          ),
          TextButton(
            onPressed: () => apriInformativa(ctx),
            child: const Text('Leggi l\'informativa privacy'),
          ),
        ],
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
  return ok == true;
}

/// Al primo accesso con un'informativa nuova chiede di accettarla.
/// Restituisce false se la persona non accetta (allora si esce dall'account).
Future<bool> controllaInformativa(
  BuildContext context,
  String ruolo,
  String? accettata,
) async {
  if (ruolo == 'admin' || accettata == informativaVersione) return true;
  final eta = ruolo == 'negoziante' ? etaMinimaNegozianti : etaMinimaClienti;
  var spunta = false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, aggiorna) => AlertDialog(
        title: const Text('Informativa privacy'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Abbiamo aggiornato l\'informativa sul trattamento dei dati '
              'personali. Per continuare a usare Jampa leggila e conferma.',
            ),
            TextButton(
              onPressed: () => apriInformativa(ctx),
              child: const Text('Leggi l\'informativa privacy'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: spunta,
              onChanged: (v) => aggiorna(() => spunta = v == true),
              title: Text(
                'Ho almeno $eta anni e ho letto l\'informativa privacy',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Esci'),
          ),
          FilledButton(
            onPressed: spunta ? () => Navigator.pop(ctx, true) : null,
            child: const Text('Continua'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  await db.rpc(
    'accetta_informativa',
    params: {'p_versione': informativaVersione},
  );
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
