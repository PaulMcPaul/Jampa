import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import 'accesso.dart';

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
      final r = await db.rpc('carosello_home');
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
    return Scaffold(
      appBar: AppBar(title: Image.asset('assets/logo-jampa.jpg', height: 40)),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Le promozioni dei negozi vicino a te',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
            ),
            SizedBox(
              height: 140,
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
            const Spacer(),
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
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (r['sponsorizzato'] == true)
            const Text(
              'Sponsorizzato',
              style: TextStyle(fontSize: 12, color: Colors.orange),
            ),
          Text(
            r['prodotto'] ?? r['negozio'] ?? '',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          Text(r['negozio'] ?? ''),
          if (r['prezzo'] != null) Text('€ ${r['prezzo']}'),
        ],
      ),
    ),
  );
}
