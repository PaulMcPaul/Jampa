import 'dart:math';

import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import 'foto.dart';
import 'mappa.dart';
import 'segnala.dart';

/// Posizione del telefono adesso (chiede il permesso se serve).
Future<Position> posizioneAttuale() async {
  var permesso = await Geolocator.checkPermission();
  if (permesso == LocationPermission.denied) {
    permesso = await Geolocator.requestPermission();
  }
  if (permesso == LocationPermission.denied ||
      permesso == LocationPermission.deniedForever) {
    throw 'Serve il permesso di posizione';
  }
  return Geolocator.getCurrentPosition();
}

/// Posizione solo se il permesso è già stato dato (non chiede nulla).
Future<Position?> posizioneSeConcessa() async {
  try {
    final p = await Geolocator.checkPermission();
    if (p != LocationPermission.always && p != LocationPermission.whileInUse) {
      return null;
    }
    return await Geolocator.getLastKnownPosition() ??
        await Geolocator.getCurrentPosition().timeout(
          const Duration(seconds: 8),
        );
  } catch (_) {
    return null;
  }
}

String distanzaTesto(num metri) => metri < 1000
    ? '${metri.round()} m'
    : '${(metri / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

String prezzoTesto(Object? prezzo) {
  if (prezzo == null) return '';
  final v = (prezzo as num).toDouble();
  return '€ ${v.toStringAsFixed(2).replaceAll('.', ',')}';
}

Future<void> chiama(String telefono) =>
    launchUrl(Uri.parse('tel:${telefono.replaceAll(' ', '')}'));

Future<void> portamiA(Object? lat, Object? lng) => launchUrl(
  Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng'),
  mode: LaunchMode.externalApplication,
);

/// Computer e tablet: qui un riquadro a tutta larghezza taglierebbe le foto.
bool schermoLargo(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= 700;

/// Foto da Supabase con riquadro grigio e icona se manca o non si carica.
/// Sul telefono e nelle miniature riempie il riquadro; sugli schermi larghi
/// si vede intera, su fondo bianco.
Widget fotoOVuoto(String? percorso, {double? larghezza, double? altezza}) =>
    Builder(
      builder: (context) {
        final vuota = percorso == null || percorso.isEmpty;
        final intera = larghezza == null && schermoLargo(context);
        return Container(
          width: larghezza,
          height: altezza,
          color: intera && !vuota ? Colors.white : Colors.black12,
          child: vuota
              ? const Icon(Icons.storefront, color: Colors.black38, size: 40)
              : Image.network(
                  urlFoto(percorso),
                  fit: intera ? BoxFit.contain : BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image, color: Colors.black38),
                ),
        );
      },
    );

// ----------------------------------------------------------------- Pagina del negozio
/// La vetrina pubblica di un negozio: foto, indirizzo, chiama, portami,
/// prodotti. La vede chiunque, anche senza account.
class NegozioPage extends StatefulWidget {
  const NegozioPage({super.key, required this.negozioId, this.prodottoId});
  final String negozioId;

  /// Prodotto da mettere in evidenza (es. toccato nel carosello).
  final String? prodottoId;

  @override
  State<NegozioPage> createState() => _NegozioPageState();
}

class _NegozioPageState extends State<NegozioPage> {
  Map<String, dynamic>? _negozio;
  List<Map<String, dynamic>> _foto = [];
  List<Map<String, dynamic>> _prodotti = [];
  String? _errore;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final n = await db
          .from('negozi')
          .select(
            'id, nome, telefono, email, indirizzo, comune, lat, lng, categorie(nome)',
          )
          .eq('id', widget.negozioId)
          .maybeSingle();
      final f = await db
          .from('foto_negozi')
          .select('percorso, ordine')
          .eq('negozio_id', widget.negozioId)
          .order('ordine');
      final p = await db
          .from('prodotti')
          .select(
            'id, nome, prezzo, descrizione, foto_prodotti(percorso, ordine)',
          )
          .eq('negozio_id', widget.negozioId)
          .order('creato_il', ascending: false);
      final prodotti = List<Map<String, dynamic>>.from(p);
      // Il prodotto toccato nel carosello va in cima
      prodotti.sort(
        (a, b) =>
            (b['id'] == widget.prodottoId ? 1 : 0) -
            (a['id'] == widget.prodottoId ? 1 : 0),
      );
      if (mounted) {
        setState(() {
          _negozio = n;
          _foto = List<Map<String, dynamic>>.from(f);
          _prodotti = prodotti;
          if (n == null) _errore = 'Negozio non disponibile';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _errore = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _negozio;
    final largo = schermoLargo(context);
    // Sugli schermi larghi il contenuto resta al centro, largo 800 al massimo
    final margine = max(0.0, (MediaQuery.sizeOf(context).width - 800) / 2);
    return Scaffold(
      appBar: AppBar(
        title: Text(n?['nome'] ?? 'Negozio'),
        actions: [if (n != null) MenuNegozio(negozioId: widget.negozioId)],
      ),
      body: n == null
          ? Center(
              child: _errore != null
                  ? Text(_errore!)
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: EdgeInsets.symmetric(horizontal: margine),
              children: [
                if (_foto.isNotEmpty)
                  SizedBox(
                    height: largo ? 400 : 200,
                    child: PageView(
                      children: [
                        for (final f in _foto) fotoOVuoto(f['percorso']),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        n['nome'],
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (n['categorie'] != null)
                        Text(
                          n['categorie']['nome'],
                          style: const TextStyle(color: Colors.black54),
                        ),
                      const SizedBox(height: 8),
                      Text(
                        [
                          n['indirizzo'],
                          n['comune'],
                        ].where((x) => x != null && x != '').join(', '),
                      ),
                      if ((n['email'] ?? '') != '') Text(n['email']),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          if ((n['telefono'] ?? '') != '')
                            OutlinedButton.icon(
                              onPressed: () => chiama(n['telefono']),
                              icon: const Icon(Icons.phone),
                              label: Text('Chiama ${n['telefono']}'),
                            ),
                          FilledButton.icon(
                            onPressed: () => portamiA(n['lat'], n['lng']),
                            icon: const Icon(Icons.directions),
                            label: const Text('Portami al negozio'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    _prodotti.isEmpty
                        ? 'Nessun prodotto in vetrina'
                        : 'Prodotti',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                for (final p in _prodotti)
                  _SchedaProdotto(
                    p,
                    negozioId: widget.negozioId,
                    evidenzia: p['id'] == widget.prodottoId,
                  ),
                const SizedBox(height: 24),
              ],
            ),
    );
  }
}

class _SchedaProdotto extends StatelessWidget {
  const _SchedaProdotto(
    this.p, {
    required this.negozioId,
    this.evidenzia = false,
  });
  final String negozioId;
  final Map<String, dynamic> p;
  final bool evidenzia;

  @override
  Widget build(BuildContext context) {
    final foto = List<Map<String, dynamic>>.from(p['foto_prodotti'] as List)
      ..sort((a, b) => (a['ordine'] as int).compareTo(b['ordine'] as int));
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      shape: evidenzia
          ? RoundedRectangleBorder(
              side: const BorderSide(color: Color(0xFF3D69AA), width: 2),
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (foto.isNotEmpty)
            SizedBox(
              height: schermoLargo(context) ? 380 : 180,
              child: PageView(
                children: [for (final f in foto) fotoOVuoto(f['percorso'])],
              ),
            ),
          ListTile(
            title: Text(
              p['nome'],
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: (p['descrizione'] ?? '') == ''
                ? null
                : Text(p['descrizione']),
            trailing: p['prezzo'] == null
                ? null
                : Text(
                    prezzoTesto(p['prezzo']),
                    style: const TextStyle(fontSize: 16),
                  ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => segnala(
                context,
                negozioId: negozioId,
                prodottoId: p['id'] as String,
                cosa: 'il prodotto',
              ),
              child: const Text('Segnala', style: TextStyle(fontSize: 12)),
            ),
          ),
          if (foto.length > 1)
            Padding(
              padding: const EdgeInsets.only(left: 16, bottom: 8),
              child: Text(
                '${foto.length} foto: scorri per vederle',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- Negozi vicini
/// Negozi entro la distanza scelta, in elenco (dal più vicino) o sulla mappa.
/// Funziona anche con le notifiche spente: la posizione si legge solo ora.
class NegoziVicini extends StatefulWidget {
  const NegoziVicini({super.key});

  @override
  State<NegoziVicini> createState() => _NegoziViciniState();
}

class _NegoziViciniState extends State<NegoziVicini> {
  static const _distanze = [0.5, 1.0, 2.0, 5.0, 10.0, 20.0];
  double _km = 2;
  bool _mappa = false;
  int? _categoria;
  List<Map<String, dynamic>> _categorie = [];
  List<Map<String, dynamic>>? _negozi;
  Position? _pos;
  String? _errore;

  @override
  void initState() {
    super.initState();
    db.from('categorie').select().order('nome').then((r) {
      if (mounted) {
        setState(() => _categorie = List<Map<String, dynamic>>.from(r));
      }
    });
    _cerca(nuovaPosizione: true);
  }

  Future<void> _cerca({bool nuovaPosizione = false}) async {
    setState(() => _errore = null);
    try {
      if (nuovaPosizione || _pos == null) _pos = await posizioneAttuale();
      final r = await db.rpc(
        'negozi_vicini',
        params: {
          'p_lat': _pos!.latitude,
          'p_lng': _pos!.longitude,
          'p_km': _km,
          'p_categoria': _categoria,
        },
      );
      if (mounted) {
        setState(() => _negozi = List<Map<String, dynamic>>.from(r as List));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _negozi = [];
          _errore = e.toString();
        });
      }
    }
  }

  String get _nessuno =>
      'Nessun negozio Jampa entro ${distanzaTesto(_km * 1000)}. '
      'Prova ad allargare la distanza.';

  void _apri(String negozioId) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => NegozioPage(negozioId: negozioId)));

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Row(
          children: [
            const Text('Entro'),
            const SizedBox(width: 8),
            DropdownButton<double>(
              value: _km,
              items: [
                for (final d in _distanze)
                  DropdownMenuItem(
                    value: d,
                    child: Text(distanzaTesto(d * 1000)),
                  ),
              ],
              onChanged: (v) {
                setState(() => _km = v!);
                _cerca();
              },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButton<int?>(
                isExpanded: true,
                value: _categoria,
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Tutte le categorie'),
                  ),
                  for (final c in _categorie)
                    DropdownMenuItem(
                      value: c['id'] as int,
                      child: Text(c['nome']),
                    ),
                ],
                onChanged: (v) {
                  setState(() => _categoria = v);
                  _cerca();
                },
              ),
            ),
          ],
        ),
      ),
      if (mappaDisponibile)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.list),
                      label: Text('Elenco'),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.map),
                      label: Text('Mappa'),
                    ),
                  ],
                  selected: {_mappa},
                  onSelectionChanged: (s) => setState(() => _mappa = s.first),
                ),
              ),
              IconButton(
                tooltip: 'Aggiorna la mia posizione',
                icon: const Icon(Icons.refresh),
                onPressed: () => _cerca(nuovaPosizione: true),
              ),
            ],
          ),
        ),
      // Senza posizione (es. permesso negato) resta l'elenco, che dice perché.
      if (_mappa && _pos != null) ...[
        if (_errore != null || (_negozi?.isEmpty ?? false))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(_errore ?? _nessuno),
          ),
        Expanded(
          child: MappaNegozi(
            centro: LatLng(_pos!.latitude, _pos!.longitude),
            raggioM: _km * 1000,
            negozi: _negozi ?? const [],
            descrizione: (n) => [
              if (n['categoria'] != null) n['categoria'],
              distanzaTesto(n['distanza_m'] as num),
              'tocca per aprire',
            ].join(' · '),
            onApri: _apri,
          ),
        ),
      ] else
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _cerca(nuovaPosizione: true),
            child: _negozi == null
                ? ListView(
                    children: const [
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ],
                  )
                : _negozi!.isEmpty
                ? ListView(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(_errore ?? _nessuno),
                      ),
                    ],
                  )
                : ListView(
                    children: [
                      for (final n in _negozi!)
                        ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: fotoOVuoto(
                              n['foto'],
                              larghezza: 56,
                              altezza: 56,
                            ),
                          ),
                          title: Text(n['nome']),
                          subtitle: Text(
                            [
                              n['categoria'],
                              [
                                n['indirizzo'],
                                n['comune'],
                              ].where((x) => x != null && x != '').join(', '),
                            ].where((x) => x != null && x != '').join('\n'),
                          ),
                          isThreeLine: true,
                          trailing: Text(distanzaTesto(n['distanza_m'] as num)),
                          onTap: () => _apri(n['id'] as String),
                        ),
                    ],
                  ),
          ),
        ),
    ],
  );
}
