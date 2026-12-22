import 'package:material_ui/material_ui.dart';

import '../main.dart';

/// Quante persone con l'app attiva sono passate vicino al negozio.
/// Il database conserva solo i numeri per giorno e distanza, mai chi è passato.
class PassaggiNegozio extends StatefulWidget {
  const PassaggiNegozio({super.key, required this.negozioId});
  final String negozioId;

  @override
  State<PassaggiNegozio> createState() => _PassaggiNegozioState();
}

class _PassaggiNegozioState extends State<PassaggiNegozio> {
  static const _raggi = [500, 1000, 3000];
  static const _giorniGrafico = 14;

  /// giorno (aaaa-mm-gg) -> raggio -> persone
  Map<String, Map<int, int>>? _dati;
  int _raggio = 500;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final r = await db.rpc(
        'passaggi_negozio',
        params: {'p_negozio': widget.negozioId, 'p_giorni': 30},
      );
      final dati = <String, Map<int, int>>{};
      for (final riga in r as List) {
        final g = riga['giorno'] as String;
        dati.putIfAbsent(g, () => {})[riga['raggio_m'] as int] =
            riga['persone'] as int;
      }
      if (mounted) setState(() => _dati = dati);
    } catch (e) {
      if (mounted) {
        setState(() => _dati = {});
        avviso(context, e);
      }
    }
  }

  static String _giorno(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  int _somma(int giorni, int raggio) {
    final oggi = DateTime.now();
    var tot = 0;
    for (var i = 0; i < giorni; i++) {
      tot += _dati![_giorno(oggi.subtract(Duration(days: i)))]?[raggio] ?? 0;
    }
    return tot;
  }

  static String _nomeRaggio(int m) => m < 1000 ? '$m m' : '${m ~/ 1000} km';

  @override
  Widget build(BuildContext context) {
    if (_dati == null) return const Center(child: CircularProgressIndicator());
    final oggi = DateTime.now();
    final giorni = [
      for (var i = 0; i < _giorniGrafico; i++) oggi.subtract(Duration(days: i)),
    ];
    final valori = [for (final d in giorni) _dati![_giorno(d)]?[_raggio] ?? 0];
    final massimo = valori.fold<int>(1, (a, b) => b > a ? b : a);
    const nomiGiorni = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];

    return RefreshIndicator(
      onRefresh: _carica,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Persone con l\'app Jampa attiva che sono entrate nel raggio del '
            'tuo negozio. Chi resta nella zona conta una volta sola; chi esce '
            'e rientra conta di nuovo. Non vediamo né salviamo chi sono.',
          ),
          const SizedBox(height: 16),
          Table(
            border: TableBorder.all(color: Colors.black12),
            children: [
              TableRow(
                children: [
                  const _Cella(''),
                  for (final r in _raggi) _Cella(_nomeRaggio(r), forte: true),
                ],
              ),
              for (final (nome, giorni) in const [
                ('Oggi', 1),
                ('Ultimi 7 giorni', 7),
                ('Ultimi 30 giorni', 30),
              ])
                TableRow(
                  children: [
                    _Cella(nome, forte: true),
                    for (final r in _raggi) _Cella('${_somma(giorni, r)}'),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            'Giorno per giorno',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              for (final r in _raggi)
                ButtonSegment(value: r, label: Text(_nomeRaggio(r))),
            ],
            selected: {_raggio},
            onSelectionChanged: (s) => setState(() => _raggio = s.first),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < giorni.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 76,
                    child: Text(
                      i == 0
                          ? 'oggi'
                          : '${nomiGiorni[giorni[i].weekday - 1]} ${giorni[i].day}',
                    ),
                  ),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: valori[i] / massimo,
                      minHeight: 14,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text('${valori[i]}', textAlign: TextAlign.right),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Cella extends StatelessWidget {
  const _Cella(this.testo, {this.forte = false});
  final String testo;
  final bool forte;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Text(
      testo,
      textAlign: TextAlign.center,
      style: forte ? const TextStyle(fontWeight: FontWeight.bold) : null,
    ),
  );
}
