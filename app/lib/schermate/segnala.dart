import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../push.dart';

const _motivi = [
  'Contenuto illegale o pericoloso',
  'Contenuto offensivo o non adatto ai minori',
  'Promozione falsa o non rispettata',
  'Marchi, foto o testi di altri',
  'Spam',
  'Altro',
];

/// Finestra «Segnala» per un negozio, un prodotto o una promozione. La può
/// usare chiunque, anche senza account; la segnalazione arriva all'admin.
Future<void> segnala(
  BuildContext context, {
  required String negozioId,
  required String cosa,
  String? prodottoId,
  String? promozioneId,
}) async {
  final testo = TextEditingController();
  final email = TextEditingController();
  String? motivo;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, aggiorna) => AlertDialog(
        title: Text('Segnala $cosa'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                hint: const Text('Che cosa non va?'),
                items: [
                  for (final m in _motivi)
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
                onChanged: (v) => aggiorna(() => motivo = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: testo,
                maxLength: 500,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Spiega meglio (facoltativo)',
                ),
              ),
              if (db.auth.currentUser == null)
                TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'La tua email (facoltativa)',
                    helperText: 'Serve solo per risponderti',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: motivo == null ? null : () => Navigator.pop(ctx, true),
            child: const Text('Invia'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  try {
    final id = await db.rpc(
      'segnala',
      params: {
        'p_negozio': negozioId,
        'p_motivo': motivo,
        'p_testo': testo.text,
        'p_email': email.text,
        'p_prodotto': prodottoId,
        'p_promozione': promozioneId,
      },
    );
    avvisoGlobale('Segnalazione ricevuta: la esaminiamo. Grazie!');
    await Push.avvisaSegnalazione(id);
  } catch (e) {
    if (context.mounted) avviso(context, e);
  }
}

/// Menu nella pagina del negozio: segnala e, con l'account, blocca/sblocca.
class MenuNegozio extends StatefulWidget {
  const MenuNegozio({super.key, required this.negozioId});
  final String negozioId;

  @override
  State<MenuNegozio> createState() => _MenuNegozioState();
}

class _MenuNegozioState extends State<MenuNegozio> {
  bool _bloccato = false;

  String? get _io => db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    if (_io == null) return;
    try {
      final r = await db
          .from('negozi_bloccati')
          .select('negozio_id')
          .eq('negozio_id', widget.negozioId)
          .maybeSingle();
      if (mounted) setState(() => _bloccato = r != null);
    } catch (e) {
      debugPrint('Negozi bloccati non letti: $e');
    }
  }

  Future<void> _blocca() async {
    try {
      if (_bloccato) {
        await db
            .from('negozi_bloccati')
            .delete()
            .eq('utente_id', _io!)
            .eq('negozio_id', widget.negozioId);
      } else {
        await db.from('negozi_bloccati').insert({
          'utente_id': _io,
          'negozio_id': widget.negozioId,
        });
      }
      if (!mounted) return;
      setState(() => _bloccato = !_bloccato);
      avviso(
        context,
        _bloccato
            ? 'Bloccato: non riceverai più promozioni da questo negozio'
            : 'Sbloccato: potrai ricevere di nuovo le sue promozioni',
      );
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'Segnala o blocca',
    onSelected: (v) => v == 'segnala'
        ? segnala(context, negozioId: widget.negozioId, cosa: 'il negozio')
        : _blocca(),
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'segnala', child: Text('Segnala negozio')),
      if (_io != null)
        PopupMenuItem(
          value: 'blocca',
          child: Text(_bloccato ? 'Sblocca negozio' : 'Blocca negozio'),
        ),
    ],
  );
}
