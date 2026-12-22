import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import 'negozio.dart';

/// Esito con cui Stripe rimanda al sito dopo il pagamento
/// (`?pagamento=ok` o `?pagamento=annullato`). Si legge una volta sola.
String? _esito = kIsWeb ? Uri.base.queryParameters['pagamento'] : null;

bool get tornaDalPagamento => _esito != null;

String? prendiEsitoPagamento() {
  final e = _esito;
  _esito = null;
  return e;
}

/// Scheda "Crediti" del negoziante: saldo, pacchetti da comprare, movimenti.
///
/// Si compra solo dal sito: per vendere crediti nell'app Android, o mettere
/// un link al sito per comprarli, Google Play chiede di aderire ai suoi
/// programmi e trattiene una commissione.
class CreditiNegozio extends StatefulWidget {
  const CreditiNegozio({
    super.key,
    required this.negozioId,
    required this.crediti,
  });
  final String negozioId;
  final int crediti;

  @override
  State<CreditiNegozio> createState() => _CreditiNegozioState();
}

class _CreditiNegozioState extends State<CreditiNegozio> {
  List<Map<String, dynamic>> _pacchetti = [];
  List<Map<String, dynamic>> _movimenti = [];
  bool _attendi = false;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  @override
  void didUpdateWidget(CreditiNegozio vecchio) {
    super.didUpdateWidget(vecchio);
    if (vecchio.crediti != widget.crediti) _carica();
  }

  Future<void> _carica() async {
    try {
      final (pacchetti, movimenti) = await (
        db
            .from('pacchetti_crediti')
            .select('id, nome, crediti, prezzo_eur')
            .eq('attivo', true)
            .gt('prezzo_eur', 0)
            .order('crediti', ascending: true),
        db
            .from('movimenti_crediti')
            .select('tipo, crediti, euro, nota, creato_il')
            .eq('negozio_id', widget.negozioId)
            .order('creato_il', ascending: false)
            .limit(50),
      ).wait;
      if (!mounted) return;
      setState(() {
        _pacchetti = pacchetti;
        _movimenti = movimenti;
      });
    } catch (e) {
      if (mounted) avviso(context, 'Crediti non caricati, riprova');
    }
  }

  Future<void> _compra(Map<String, dynamic> p) async {
    setState(() => _attendi = true);
    try {
      final r = await db.functions.invoke(
        'crea-pagamento',
        body: {
          'negozio': widget.negozioId,
          'pacchetto': p['id'],
          'ritorno': '${Uri.base.origin}${Uri.base.path}',
        },
      );
      // Stessa scheda: a pagamento finito Stripe riporta qui.
      await launchUrl(
        Uri.parse((r.data as Map)['url'] as String),
        webOnlyWindowName: '_self',
      );
    } on FunctionException catch (e) {
      final d = e.details;
      if (mounted) {
        avviso(
          context,
          d is Map && d['errore'] != null
              ? d['errore']
              : 'I pagamenti non sono ancora attivi',
        );
      }
    } catch (_) {
      if (mounted) avviso(context, 'Pagamento non avviato, riprova');
    } finally {
      if (mounted) setState(() => _attendi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '${widget.crediti} crediti disponibili',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        if (kIsWeb) ...[
          for (final p in _pacchetti)
            _Pacchetto(p, onCompra: _attendi ? null : () => _compra(p)),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(
              'Paghi sulla pagina sicura di Stripe. Jampa non vede i dati '
              'della tua carta.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ] else
          const Text(
            'Qui vedi il saldo e i movimenti. I crediti si acquistano dal '
            'sito Jampa, entrando con lo stesso account.',
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 24, 4, 4),
          child: Text(
            'Movimenti',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        for (final m in _movimenti)
          ListTile(
            dense: true,
            title: Text(m['nota'] ?? m['tipo']),
            subtitle: Text(
              [
                _giorno(m['creato_il']),
                if (m['euro'] != null) prezzoTesto(m['euro']),
              ].join(' · '),
            ),
            trailing: Text(
              '${(m['crediti'] as int) > 0 ? '+' : ''}${m['crediti']}',
              style: TextStyle(
                color: (m['crediti'] as int) < 0 ? Colors.red : Colors.green,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
      ],
    );
  }
}

/// Un pacchetto in vendita. Sugli schermi stretti il tasto sta sotto il
/// prezzo, a tutta larghezza; su quelli larghi resta a destra.
class _Pacchetto extends StatelessWidget {
  const _Pacchetto(this.p, {required this.onCompra});
  final Map<String, dynamic> p;
  final VoidCallback? onCompra;

  @override
  Widget build(BuildContext context) {
    final crediti = Text(
      '${p['crediti']} crediti',
      style: const TextStyle(fontWeight: FontWeight.bold),
    );
    final prezzo = Text('${p['nome']} · ${prezzoTesto(p['prezzo_eur'])}');
    final tasto = FilledButton(
      onPressed: onCompra,
      child: const Text('Compra'),
    );
    return Card(
      child: LayoutBuilder(
        builder: (_, spazio) => spazio.maxWidth >= 600
            ? ListTile(title: crediti, subtitle: prezzo, trailing: tasto)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(title: crediti, subtitle: prezzo),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: tasto,
                  ),
                ],
              ),
      ),
    );
  }
}

String _giorno(Object? iso) {
  final d = DateTime.parse(iso as String).toLocal();
  String due(int n) => n.toString().padLeft(2, '0');
  return '${due(d.day)}/${due(d.month)}/${d.year} ${due(d.hour)}:${due(d.minute)}';
}
