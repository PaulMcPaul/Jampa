import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileObject;

import '../main.dart';
import '../push.dart';
import 'accesso.dart';
import 'foto.dart';
import 'negozio.dart';

/// Colonne pubbliche del negozio (il saldo crediti si legge a parte).
const _colonneNegozio =
    'id, nome, titolare, email, telefono, categoria_id, indirizzo, comune, provincia, regione, lat, lng';

class NegoziantePage extends StatefulWidget {
  const NegoziantePage({super.key});

  @override
  State<NegoziantePage> createState() => _NegoziantePageState();
}

class _NegoziantePageState extends State<NegoziantePage> {
  Map<String, dynamic>? _negozio;
  int _crediti = 0;
  bool _caricato = false;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    final r = await db
        .from('negozi')
        .select(_colonneNegozio)
        .eq('proprietario_id', db.auth.currentUser!.id)
        .maybeSingle();
    var crediti = 0;
    if (r != null) {
      crediti =
          (await db.rpc('crediti_negozio', params: {'p_negozio': r['id']})
              as int?) ??
          0;
    }
    if (mounted) {
      setState(() {
        _negozio = r;
        _crediti = crediti;
        _caricato = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_caricato) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_negozio == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Apri il tuo negozio'),
          actions: const [EsciButton()],
        ),
        body: _NuovoNegozio(onCreato: _carica),
      );
    }
    final id = _negozio!['id'] as String;
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_negozio!['nome']),
          actions: [
            Center(child: Text('$_crediti crediti  ')),
            const EsciButton(),
          ],
          bottom: const TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'Negozio'),
              Tab(text: 'Prodotti'),
              Tab(text: 'Promozione'),
              Tab(text: 'Storico'),
              Tab(text: 'Cassa QR'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _ProfiloNegozio(negozio: _negozio!),
            _Prodotti(negozioId: id),
            _NuovaPromozione(
              negozio: _negozio!,
              crediti: _crediti,
              onInviata: _carica,
            ),
            _Storico(negozioId: id),
            _CassaQr(negozioId: id),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- Nuovo negozio
class _NuovoNegozio extends StatefulWidget {
  const _NuovoNegozio({required this.onCreato});
  final VoidCallback onCreato;

  @override
  State<_NuovoNegozio> createState() => _NuovoNegozioState();
}

class _NuovoNegozioState extends State<_NuovoNegozio> {
  final _nome = TextEditingController();
  final _telefono = TextEditingController();
  final _email = TextEditingController();
  final _indirizzo = TextEditingController();
  final _comune = TextEditingController(text: 'Busto Arsizio');
  List<Map<String, dynamic>> _categorie = [];
  int? _categoria;

  @override
  void initState() {
    super.initState();
    db.from('categorie').select().order('nome').then((r) {
      if (mounted) {
        setState(() => _categorie = List<Map<String, dynamic>>.from(r));
      }
    });
  }

  Future<void> _crea() async {
    try {
      // Il negoziante crea il negozio mentre è in negozio: usiamo la sua posizione.
      final pos = await posizioneAttuale();
      await db.from('negozi').insert({
        'proprietario_id': db.auth.currentUser!.id,
        'nome': _nome.text.trim(),
        'telefono': _telefono.text.trim(),
        'email': _email.text.trim(),
        'indirizzo': _indirizzo.text.trim(),
        'comune': _comune.text.trim(),
        'categoria_id': _categoria,
        'lat': pos.latitude,
        'lng': pos.longitude,
      });
      if (mounted) {
        avviso(context, 'Negozio creato con 50 crediti di benvenuto');
      }
      widget.onCreato();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      TextField(
        controller: _nome,
        decoration: const InputDecoration(labelText: 'Nome del negozio'),
      ),
      DropdownButtonFormField<int>(
        initialValue: _categoria,
        decoration: const InputDecoration(labelText: 'Categoria'),
        items: [
          for (final c in _categorie)
            DropdownMenuItem(value: c['id'] as int, child: Text(c['nome'])),
        ],
        onChanged: (v) => setState(() => _categoria = v),
      ),
      TextField(
        controller: _indirizzo,
        decoration: const InputDecoration(labelText: 'Indirizzo'),
      ),
      TextField(
        controller: _comune,
        decoration: const InputDecoration(labelText: 'Comune'),
      ),
      TextField(
        controller: _telefono,
        decoration: const InputDecoration(labelText: 'Telefono'),
      ),
      TextField(
        controller: _email,
        decoration: const InputDecoration(labelText: 'Email del negozio'),
      ),
      const SizedBox(height: 12),
      const Text(
        'La posizione del negozio sarà quella del telefono adesso: crealo mentre sei in negozio.',
      ),
      const SizedBox(height: 12),
      FilledButton(onPressed: _crea, child: const Text('Crea negozio')),
    ],
  );
}

// ----------------------------------------------------------------- Profilo negozio
class _ProfiloNegozio extends StatelessWidget {
  const _ProfiloNegozio({required this.negozio});
  final Map<String, dynamic> negozio;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        negozio['nome'],
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      ),
      Text(
        [
          negozio['indirizzo'],
          negozio['comune'],
        ].where((x) => x != null && x != '').join(', '),
      ),
      if ((negozio['telefono'] ?? '') != '')
        Text('Telefono: ${negozio['telefono']}'),
      if ((negozio['email'] ?? '') != '') Text('Email: ${negozio['email']}'),
      const SizedBox(height: 24),
      GalleriaFoto(
        tabella: 'foto_negozi',
        colonna: 'negozio_id',
        id: negozio['id'],
        titolo: 'Foto del negozio',
      ),
      const SizedBox(height: 24),
      GalleriaFoto(
        tabella: 'foto_profili',
        colonna: 'profilo_id',
        id: db.auth.currentUser!.id,
        titolo: 'La tua foto profilo',
      ),
    ],
  );
}

// ----------------------------------------------------------------- Prodotti
class _Prodotti extends StatefulWidget {
  const _Prodotti({required this.negozioId});
  final String negozioId;

  @override
  State<_Prodotti> createState() => _ProdottiState();
}

class _ProdottiState extends State<_Prodotti> {
  List<Map<String, dynamic>> _lista = [];

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    final r = await db
        .from('prodotti')
        .select(
          'id, nome, prezzo, descrizione, foto_prodotti(percorso, ordine)',
        )
        .eq('negozio_id', widget.negozioId)
        .order('creato_il', ascending: false);
    if (mounted) setState(() => _lista = List<Map<String, dynamic>>.from(r));
  }

  /// Nuovo prodotto (p == null) o modifica di uno esistente:
  /// nome, prezzo, descrizione, foto da aggiungere o togliere, elimina.
  Future<void> _scheda([Map<String, dynamic>? p]) async {
    final nome = TextEditingController(text: p?['nome'] ?? '');
    final prezzo = TextEditingController(
      text: p?['prezzo'] == null ? '' : p!['prezzo'].toString(),
    );
    final descr = TextEditingController(text: p?['descrizione'] ?? '');
    final nuove = <XFile>[];
    final esistenti = p == null
        ? <Map<String, dynamic>>[]
        : (List<Map<String, dynamic>>.from(p['foto_prodotti'] as List)..sort(
            (a, b) => (a['ordine'] as int).compareTo(b['ordine'] as int),
          ));
    final daTogliere = <Map<String, dynamic>>[];
    final esito = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, aggiorna) => AlertDialog(
          title: Text(p == null ? 'Nuovo prodotto' : 'Modifica prodotto'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nome,
                  decoration: const InputDecoration(labelText: 'Nome'),
                ),
                TextField(
                  controller: prezzo,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Prezzo (€)'),
                ),
                TextField(
                  controller: descr,
                  maxLines: 3,
                  minLines: 1,
                  decoration: const InputDecoration(labelText: 'Descrizione'),
                ),
                const SizedBox(height: 12),
                if (esistenti.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in esistenti)
                        Stack(
                          children: [
                            fotoOVuoto(
                              f['percorso'],
                              larghezza: 72,
                              altezza: 72,
                            ),
                            Positioned(
                              right: -8,
                              top: -8,
                              child: IconButton(
                                tooltip: 'Togli foto',
                                icon: const Icon(
                                  Icons.cancel,
                                  color: Colors.red,
                                ),
                                onPressed: () => aggiorna(() {
                                  esistenti.remove(f);
                                  daTogliere.add(f);
                                }),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.photo_library),
                  label: Text(
                    nuove.isEmpty
                        ? 'Aggiungi foto'
                        : '${nuove.length} foto nuove scelte',
                  ),
                  onPressed: () async {
                    final scelte = await scegliFoto();
                    aggiorna(() => nuove.addAll(scelte));
                  },
                ),
              ],
            ),
          ),
          actions: [
            if (p != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'elimina'),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('Elimina'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'salva'),
              child: const Text('Salva'),
            ),
          ],
        ),
      ),
    );
    if (esito == null) return;
    try {
      if (esito == 'elimina') {
        if (!mounted) return;
        final sicuro = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: Text('Eliminare «${p!['nome']}» e le sue foto?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('No'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Elimina'),
              ),
            ],
          ),
        );
        if (sicuro != true) return;
        final percorsi = [
          for (final f in p!['foto_prodotti'] as List) f['percorso'] as String,
        ];
        await db.from('prodotti').delete().eq('id', p['id']);
        if (percorsi.isNotEmpty) {
          await db.storage.from('foto').remove(percorsi);
        }
        if (mounted) avviso(context, 'Prodotto eliminato');
        await _carica();
        return;
      }
      if (nome.text.trim().isEmpty) throw 'Scrivi il nome del prodotto';
      final dati = {
        'nome': nome.text.trim(),
        'prezzo': double.tryParse(prezzo.text.replaceAll(',', '.')),
        'descrizione': descr.text.trim(),
      };
      final String id;
      if (p == null) {
        final r = await db
            .from('prodotti')
            .insert({'negozio_id': widget.negozioId, ...dati})
            .select('id')
            .single();
        id = r['id'];
      } else {
        id = p['id'];
        await db.from('prodotti').update(dati).eq('id', id);
      }
      for (final f in daTogliere) {
        await db
            .from('foto_prodotti')
            .delete()
            .eq('prodotto_id', id)
            .eq('percorso', f['percorso']);
        await db.storage.from('foto').remove([f['percorso']]);
      }
      var ordine = esistenti.isEmpty
          ? 0
          : esistenti
                    .map((f) => f['ordine'] as int)
                    .reduce((a, b) => a > b ? a : b) +
                1;
      for (final f in nuove) {
        final percorso = await caricaFoto(f);
        await db.from('foto_prodotti').insert({
          'prodotto_id': id,
          'percorso': percorso,
          'ordine': ordine++,
        });
      }
      if (mounted) {
        avviso(
          context,
          p == null ? 'Prodotto aggiunto' : 'Prodotto aggiornato',
        );
      }
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _scheda(),
      icon: const Icon(Icons.add),
      label: const Text('Prodotto'),
    ),
    body: _lista.isEmpty
        ? const Center(child: Text('Nessun prodotto. Aggiungi il primo!'))
        : ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  'Tocca un prodotto per modificarlo o eliminarlo.',
                  style: TextStyle(color: Colors.black54),
                ),
              ),
              for (final p in _lista)
                ListTile(
                  leading: _miniatura(p['foto_prodotti'] as List),
                  title: Text(p['nome']),
                  subtitle: Text(p['descrizione'] ?? ''),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (p['prezzo'] != null) Text(prezzoTesto(p['prezzo'])),
                      const Icon(Icons.edit, size: 18),
                    ],
                  ),
                  onTap: () => _scheda(p),
                ),
            ],
          ),
  );

  Widget _miniatura(List foto) {
    if (foto.isEmpty) return fotoOVuoto(null, larghezza: 56, altezza: 56);
    foto.sort((a, b) => (a['ordine'] as int).compareTo(b['ordine'] as int));
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: fotoOVuoto(foto.first['percorso'], larghezza: 56, altezza: 56),
    );
  }
}

// ----------------------------------------------------------------- Promozione
class _NuovaPromozione extends StatefulWidget {
  const _NuovaPromozione({
    required this.negozio,
    required this.crediti,
    required this.onInviata,
  });
  final Map<String, dynamic> negozio;
  final int crediti;
  final VoidCallback onInviata;

  @override
  State<_NuovaPromozione> createState() => _NuovaPromozioneState();
}

class _NuovaPromozioneState extends State<_NuovaPromozione> {
  final _titolo = TextEditingController();
  final _testo = TextEditingController();
  final _sconto = TextEditingController();
  XFile? _foto;
  Uint8List? _anteprimaFoto;
  bool _invio = false;
  String _modo = 'raggio';
  double _km = 1;
  int? _raggiunti;
  int? _vicini;

  Map<String, dynamic> get _target => {
    'p_negozio': widget.negozio['id'],
    'p_modo': _modo,
    'p_raggio_km': _km,
    'p_comune': widget.negozio['comune'],
    'p_provincia': widget.negozio['provincia'],
    'p_regione': widget.negozio['regione'],
  };

  @override
  void initState() {
    super.initState();
    _anteprima();
  }

  Future<void> _anteprima() async {
    try {
      final n = await db.rpc('anteprima_promozione', params: _target);
      final v = await db.rpc(
        'persone_vicine',
        params: {'p_negozio': widget.negozio['id']},
      );
      if (mounted) {
        setState(() {
          _raggiunti = n as int;
          _vicini = v as int;
        });
      }
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _invia() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(
          'Inviare «${_titolo.text}» a $_raggiunti persone per $_raggiunti crediti?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Invia'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _invio = true);
    String? percorso;
    try {
      if (_foto != null) percorso = await caricaFoto(_foto!);
      final id = await db.rpc(
        'invia_promozione',
        params: {
          ..._target,
          'p_titolo': _titolo.text.trim(),
          'p_testo': _testo.text.trim(),
          'p_sconto': int.tryParse(_sconto.text),
          'p_prodotto': null,
          'p_categoria': null,
          'p_foto': percorso,
        },
      );
      final push = await Push.inviaPromozione(id as String);
      if (mounted) {
        avviso(
          context,
          'Promozione inviata a $_raggiunti persone'
          '${push != null && push > 0 ? ' ($push notifiche sul telefono)' : ''}',
        );
      }
      _titolo.clear();
      _testo.clear();
      _sconto.clear();
      setState(() => _foto = null);
      widget.onInviata();
    } catch (e) {
      // Promozione non partita: la foto appena caricata non serve più
      if (percorso != null) {
        await db.storage
            .from('foto')
            .remove([percorso])
            .catchError((_) => <FileObject>[]);
      }
      if (mounted) avviso(context, e);
    } finally {
      if (mounted) setState(() => _invio = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      if (_vicini != null)
        Text(
          'Adesso ci sono $_vicini persone con Jampa entro 1 km dal negozio.',
        ),
      TextField(
        controller: _titolo,
        decoration: const InputDecoration(labelText: 'Titolo'),
      ),
      TextField(
        controller: _testo,
        decoration: const InputDecoration(labelText: 'Testo'),
      ),
      TextField(
        controller: _sconto,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Sconto % (facoltativo)'),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          if (_anteprimaFoto != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  _anteprimaFoto!,
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          TextButton.icon(
            icon: const Icon(Icons.add_a_photo),
            label: Text(_foto == null ? 'Aggiungi una foto' : 'Cambia foto'),
            onPressed: () async {
              final f = await ImagePicker().pickImage(
                source: ImageSource.gallery,
                maxWidth: 1600,
                imageQuality: 85,
              );
              if (f == null) return;
              final byte = await f.readAsBytes();
              setState(() {
                _foto = f;
                _anteprimaFoto = byte;
              });
            },
          ),
          if (_foto != null)
            IconButton(
              tooltip: 'Togli foto',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _foto = null),
            ),
        ],
      ),
      const SizedBox(height: 16),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'raggio', label: Text('Raggio')),
          ButtonSegment(value: 'comune', label: Text('Comune')),
          ButtonSegment(value: 'provincia', label: Text('Provincia')),
          ButtonSegment(value: 'regione', label: Text('Regione')),
        ],
        selected: {_modo},
        onSelectionChanged: (s) {
          setState(() => _modo = s.first);
          _anteprima();
        },
      ),
      if (_modo == 'raggio')
        Slider(
          value: _km,
          min: 0.5,
          max: 10,
          divisions: 19,
          label: '${_km.toStringAsFixed(1)} km',
          onChanged: (v) => setState(() => _km = v),
          onChangeEnd: (_) => _anteprima(),
        ),
      const SizedBox(height: 8),
      Text(
        'Persone raggiunte: ${_raggiunti ?? '...'} · Crediti disponibili: ${widget.crediti}',
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: (_raggiunti ?? 0) > 0 && !_invio ? _invia : null,
        child: Text(_invio ? 'Invio in corso...' : 'Invia promozione'),
      ),
    ],
  );
}

// ----------------------------------------------------------------- Storico promozioni
class _Storico extends StatefulWidget {
  const _Storico({required this.negozioId});
  final String negozioId;

  @override
  State<_Storico> createState() => _StoricoState();
}

class _StoricoState extends State<_Storico> {
  List<Map<String, dynamic>>? _lista;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final r = await db.rpc(
        'storico_promozioni',
        params: {'p_negozio': widget.negozioId},
      );
      if (mounted) {
        setState(() => _lista = List<Map<String, dynamic>>.from(r as List));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _lista = []);
        avviso(context, e);
      }
    }
  }

  Future<void> _annulla(Map<String, dynamic> p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(
          'Annullare «${p['titolo']}»? I clienti non potranno più usare il QR. '
          'I crediti spesi non tornano indietro.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Annulla promozione'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await db.rpc('annulla_promozione', params: {'p_promozione': p['id']});
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  String _data(String iso) {
    final d = DateTime.parse(iso).toLocal();
    String due(int n) => n.toString().padLeft(2, '0');
    return '${due(d.day)}/${due(d.month)}/${d.year} ${due(d.hour)}:${due(d.minute)}';
  }

  String _dove(Map<String, dynamic> p) => switch (p['modo']) {
    'raggio' => 'entro ${p['raggio_km']} km',
    'comune' => 'nel comune',
    'provincia' => 'in provincia',
    _ => 'in regione',
  };

  Widget _numero(String valore, String etichetta) => Expanded(
    child: Column(
      children: [
        Text(
          valore,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        Text(etichetta, style: const TextStyle(fontSize: 12)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final lista = _lista;
    if (lista == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _carica,
      child: lista.isEmpty
          ? ListView(
              children: const [
                Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Non hai ancora inviato promozioni.'),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final p in lista)
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          leading: p['foto'] == null
                              ? null
                              : ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: fotoOVuoto(
                                    p['foto'],
                                    larghezza: 56,
                                    altezza: 56,
                                  ),
                                ),
                          title: Text(
                            p['titolo'],
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              decoration: p['annullata'] == true
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          subtitle: Text(
                            '${_data(p['creata_il'])} · ${_dove(p)} · '
                            '${p['costo']} crediti'
                            '${p['annullata'] == true ? ' · ANNULLATA' : ''}'
                            '${(p['testo'] ?? '') != '' ? '\n${p['testo']}' : ''}',
                          ),
                          isThreeLine: (p['testo'] ?? '') != '',
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          child: Row(
                            children: [
                              _numero('${p['raggiunti']}', 'raggiunti'),
                              _numero(
                                '${p['aperte']}'
                                    '${(p['raggiunti'] as int) > 0 ? ' (${((p['aperte'] as int) * 100 / (p['raggiunti'] as int)).round()}%)' : ''}',
                                'aperte',
                              ),
                              _numero('${p['portami']}', 'portami'),
                              _numero('${p['acquisti']}', 'acquisti QR'),
                            ],
                          ),
                        ),
                        if (p['annullata'] != true)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => _annulla(p),
                              child: const Text('Annulla promozione'),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

// ----------------------------------------------------------------- Cassa QR
class _CassaQr extends StatefulWidget {
  const _CassaQr({required this.negozioId});
  final String negozioId;

  @override
  State<_CassaQr> createState() => _CassaQrState();
}

class _CassaQrState extends State<_CassaQr> {
  final _codice = TextEditingController();
  bool _occupato = false;

  Future<void> _registra(String codice) async {
    if (_occupato) return;
    _occupato = true;
    try {
      final titolo = await db.rpc(
        'registra_vendita_qr',
        params: {'p_negozio': widget.negozioId, 'p_codice': codice},
      );
      if (mounted) {
        avviso(
          context,
          'Vendita registrata per «$titolo». Il cliente riceve 10 punti.',
        );
      }
    } catch (e) {
      if (mounted) avviso(context, e);
    } finally {
      await Future.delayed(const Duration(seconds: 2));
      _occupato = false;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Inquadra il QR che il cliente ti mostra in cassa.'),
      ),
      Expanded(
        child: MobileScanner(
          onDetect: (cattura) {
            final v = cattura.barcodes.firstOrNull?.rawValue;
            if (v != null && v.startsWith('JAMPA:')) _registra(v);
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _codice,
                decoration: const InputDecoration(
                  labelText: 'Oppure scrivi il codice (J-...)',
                ),
              ),
            ),
            IconButton(
              onPressed: () => _registra(_codice.text),
              icon: const Icon(Icons.check),
            ),
          ],
        ),
      ),
    ],
  );
}
