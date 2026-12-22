import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import 'accesso.dart';
import 'crediti.dart';
import 'negozio.dart';

/// Homepage: titolo, carosello (sponsorizzati + ultimi prodotti), due tasti
/// e il link piccolo per l'amministratore in basso a sinistra.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Map<String, dynamic>> _carosello = [];
  final _pagine = PageController();
  Timer? _giro;

  @override
  void initState() {
    super.initState();
    _carica();
    // Di ritorno dalla pagina di pagamento: subito nell'area negoziante.
    if (tornaDalPagamento) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _apri('negoziante'));
    }
    _giro = Timer.periodic(const Duration(milliseconds: 4500), (_) {
      if (_carosello.isEmpty || !_pagine.hasClients) return;
      final prossima = ((_pagine.page?.round() ?? 0) + 1) % _carosello.length;
      _pagine.animateToPage(
        prossima,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  Future<void> _carica() async {
    try {
      // Se il permesso di posizione c'è già, prima i negozi vicini.
      final pos = await posizioneSeConcessa();
      final r = await db.rpc(
        'carosello_home',
        params: {'p_lat': pos?.latitude, 'p_lng': pos?.longitude},
      );
      if (!mounted) return;
      setState(() => _carosello = List<Map<String, dynamic>>.from(r as List));
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  void dispose() {
    _giro?.cancel();
    _pagine.dispose();
    super.dispose();
  }

  void _apri(String ruolo) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => AccessoPage(ruolo: ruolo)));

  @override
  Widget build(BuildContext context) {
    final largo = schermoLargo(context);
    final altezzaLogo = largo ? 120.0 : 96.0;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: altezzaLogo + 24,
        title: Image.asset(
          'assets/logo-jampa.png',
          height: altezzaLogo,
          filterQuality: FilterQuality.medium,
          semanticLabel: 'Jampa. Make your business, JUMP!',
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'I negozi vicino a te',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 800),
                      height: largo ? 460 : 340,
                      child: _carosello.isEmpty
                          ? const Center(
                              child: Text('Presto qui i prodotti dei negozi'),
                            )
                          : PageView.builder(
                              controller: _pagine,
                              itemCount: _carosello.length,
                              itemBuilder: (_, i) => _Scheda(_carosello[i]),
                            ),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        FilledButton(
                          onPressed: () => _apri('negoziante'),
                          child: const Text('Negoziante'),
                        ),
                        FilledButton(
                          onPressed: () => _apri('utente'),
                          child: const Text('Utente'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(title: const Text('Negozi vicini')),
                            body: const NegoziVicini(),
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.near_me),
                      label: const Text('Cerca negozi vicini'),
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: TextButton(
                onPressed: () => _apri('admin'),
                child: const Text(
                  'Accesso amministratore',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Scheda extends StatelessWidget {
  const _Scheda(this.r);
  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(horizontal: 24),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NegozioPage(
            negozioId: r['negozio_id'],
            prodottoId: r['prodotto_id'],
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: fotoOVuoto(r['foto'])),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (r['sponsorizzato'] == true)
                        const Text(
                          'Sponsorizzato',
                          style: TextStyle(fontSize: 12, color: Colors.orange),
                        ),
                      Text(
                        r['prodotto'] ?? r['negozio'] ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        r['negozio'] ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (r['prezzo'] != null)
                  Text(
                    prezzoTesto(r['prezzo']),
                    style: const TextStyle(fontSize: 18),
                  ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
