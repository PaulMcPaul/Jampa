import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileObject;

import '../main.dart';
import '../privacy.dart';
import '../push.dart';
import 'accesso.dart';
import 'crediti.dart';
import 'foto.dart';
import 'negozio.dart';
import 'passaggi.dart';
import 'posizione_negozio.dart';

/// Colonne pubbliche del negozio (il saldo crediti si legge a parte).
const _colonneNegozio =
    'id, nome, titolare, email, telefono, categoria_id, indirizzo, comune, provincia, regione, lat, lng, '
    'sospeso, sospeso_il, motivo_sospensione';

class NegoziantePage extends StatefulWidget {
  const NegoziantePage({super.key});

  @override
  State<NegoziantePage> createState() => _NegoziantePageState();
}

class _NegoziantePageState extends State<NegoziantePage> {
  Map<String, dynamic>? _negozio;
  int _crediti = 0;
  bool _caricato = false;
  final _apriCrediti = tornaDalPagamento;

  @override
  void initState() {
    super.initState();
    _avvia();
  }

  Future<void> _avvia() async {
    final esito = prendiEsitoPagamento();
    await _carica();
    if (esito == null || _negozio == null || !mounted) return;
    if (esito != 'ok') {
      avviso(context, 'Pagamento annullato: non hai speso nulla');
      return;
    }
    // La conferma di Stripe arriva di solito in pochi secondi.
    avviso(context, 'Pagamento ricevuto, sto aggiungendo i crediti...');
    for (var i = 0; i < 10; i++) {
      final ultimo = await db
          .from('pagamenti')
          .select('stato, crediti')
          .eq('negozio_id', _negozio!['id'])
          .order('creato_il', ascending: false)
          .limit(1)
          .maybeSingle();
      if (!mounted) return;
      if (ultimo?['stato'] == 'pagato') {
        await _carica();
        if (mounted) avviso(context, 'Aggiunti ${ultimo!['crediti']} crediti');
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
    }
    avviso(
      context,
      'Il pagamento è in elaborazione: i crediti arrivano appena confermato',
    );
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
          actions: const [PrivacyButton(), EsciButton()],
        ),
        body: _NuovoNegozio(onCreato: _carica),
      );
    }
    final id = _negozio!['id'] as String;
    return DefaultTabController(
      length: 7,
      initialIndex: _apriCrediti ? 3 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_negozio!['nome']),
          actions: [
            Center(child: Text('$_crediti crediti  ')),
            const PrivacyButton(),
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
              Tab(text: 'Crediti'),
              Tab(text: 'Storico'),
              Tab(text: 'Passaggi'),
              Tab(text: 'Cassa QR'),
            ],
          ),
        ),
        body: _conAvviso(
          TabBarView(
            children: [
              DatiNegozio(
                key: ValueKey(_negozio),
                negozio: _negozio!,
                onSalvato: _carica,
                fotoProfiloDi: db.auth.currentUser!.id,
              ),
              ProdottiNegozio(negozioId: id),
              _NuovaPromozione(
                negozio: _negozio!,
                crediti: _crediti,
                onInviata: _carica,
              ),
              CreditiNegozio(negozioId: id, crediti: _crediti),
              StoricoPromozioni(negozioId: id),
              PassaggiNegozio(negozioId: id),
              _CassaQr(negozioId: id),
            ],
          ),
        ),
      ),
    );
  }

  /// Negozio sospeso dall'amministratore: lo si legge in cima a ogni scheda.
  Widget _conAvviso(Widget pagina) => _negozio!['sospeso'] != true
      ? pagina
      : Column(
          children: [
            AvvisoSospeso(negozio: _negozio!),
            Expanded(child: pagina),
          ],
        );
}

/// Riquadro rosso «negozio sospeso», per il negoziante e per l'amministratore.
class AvvisoSospeso extends StatelessWidget {
  const AvvisoSospeso({super.key, required this.negozio, this.azione});
  final Map<String, dynamic> negozio;

  /// Solo per l'amministratore: scrivere al negoziante.
  final Widget? azione;

  @override
  Widget build(BuildContext context) {
    final il = DateTime.tryParse('${negozio['sospeso_il']}')?.toLocal();
    final motivo = negozio['motivo_sospensione'] as String?;
    final colori = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: colori.errorContainer,
      // Con il testo ingrandito l'avviso scorre e non copre la pagina.
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.35,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${azione == null ? 'Il tuo negozio' : 'Questo negozio'} è '
              'sospeso${il == null ? '' : ' dal ${il.day}/${il.month}/${il.year}'} '
              'e non è visibile ai clienti.',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: colori.onErrorContainer,
              ),
            ),
            if (motivo != null)
              Text(
                'Motivo: $motivo',
                style: TextStyle(color: colori.onErrorContainer),
              ),
            if (azione != null)
              azione!
            else ...[
              Text(
                'Non puoi inviare promozioni né comprare crediti. Il saldo '
                'resta. Se pensi che sia un errore, scrivi a Jampa: i contatti '
                'e le regole sono negli articoli A1, A7 e C10 dei termini.',
                style: TextStyle(color: colori.onErrorContainer),
              ),
              TextButton(
                onPressed: () => apriTermini(context),
                child: const Text('Leggi i termini d\'uso'),
              ),
            ],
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

class _NuovoNegozioState extends State<_NuovoNegozio>
    with PosizioneNegozio<_NuovoNegozio> {
  final _nome = TextEditingController();
  final _telefono = TextEditingController();
  final _email = TextEditingController();
  final _indirizzo = TextEditingController();
  final _comune = TextEditingController(text: 'Busto Arsizio');

  @override
  TextEditingController get indirizzo => _indirizzo;
  @override
  TextEditingController get comune => _comune;
  @override
  bool get giaAperto => false;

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
    if (_nome.text.trim().isEmpty) {
      avviso(context, 'Scrivi il nome del negozio');
      return;
    }
    if (_comune.text.trim().isEmpty) {
      avviso(context, 'Scrivi il comune');
      return;
    }
    // Posizione non ancora scelta, o indirizzo cambiato dopo: la cerchiamo
    // adesso e il negoziante la controlla prima di confermare.
    if (posizioneDaCercare) {
      if (_indirizzo.text.trim().isEmpty) {
        avviso(context, 'Scrivi l\'indirizzo, oppure usa il GPS');
        return;
      }
      await cercaDaIndirizzo(
        poi: 'Controlla il segnaposto, poi premi di nuovo «Crea negozio»',
      );
      return;
    }
    if (approssimata) {
      avviso(context, 'Sposta il segnaposto sul punto giusto del negozio');
      return;
    }
    setState(() => occupato = true);
    try {
      await db.from('negozi').insert({
        'proprietario_id': db.auth.currentUser!.id,
        'nome': _nome.text.trim(),
        'telefono': _telefono.text.trim(),
        'email': _email.text.trim(),
        'indirizzo': _indirizzo.text.trim(),
        'comune': _comune.text.trim(),
        'categoria_id': _categoria,
        ...datiPosizione,
      });
      if (mounted) {
        avviso(context, 'Negozio creato con 50 crediti di benvenuto');
      }
      widget.onCreato();
    } catch (e) {
      if (mounted) avviso(context, e);
    } finally {
      if (mounted) setState(() => occupato = false);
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
      const SizedBox(height: 16),
      ...sezionePosizione(),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: occupato ? null : _crea,
        child: const Text('Crea negozio'),
      ),
    ],
  );
}

// ----------------------------------------------------------------- Profilo negozio
/// Dati del negozio modificabili (dal negoziante e dall'amministratore):
/// nome, titolare, categoria, indirizzo, telefono, email e posizione.
class DatiNegozio extends StatefulWidget {
  const DatiNegozio({
    super.key,
    required this.negozio,
    required this.onSalvato,
    this.fotoProfiloDi,
  });
  final Map<String, dynamic> negozio;
  final VoidCallback onSalvato;

  /// Account di cui mostrare la foto profilo (null = nessuna).
  final String? fotoProfiloDi;

  @override
  State<DatiNegozio> createState() => _DatiNegozioState();
}

class _DatiNegozioState extends State<DatiNegozio>
    with PosizioneNegozio<DatiNegozio> {
  late final _nome = TextEditingController(text: widget.negozio['nome']);
  late final _titolare = TextEditingController(
    text: widget.negozio['titolare'] ?? '',
  );
  late final _indirizzo = TextEditingController(
    text: widget.negozio['indirizzo'] ?? '',
  );
  late final _comune = TextEditingController(
    text: widget.negozio['comune'] ?? '',
  );
  late final _telefono = TextEditingController(
    text: widget.negozio['telefono'] ?? '',
  );
  late final _email = TextEditingController(
    text: widget.negozio['email'] ?? '',
  );
  late int? _categoria = widget.negozio['categoria_id'] as int?;

  @override
  TextEditingController get indirizzo => _indirizzo;
  @override
  TextEditingController get comune => _comune;
  @override
  bool get giaAperto => true;

  List<Map<String, dynamic>> _categorie = [];

  @override
  void initState() {
    super.initState();
    punto = LatLng(
      (widget.negozio['lat'] as num).toDouble(),
      (widget.negozio['lng'] as num).toDouble(),
    );
    db.from('categorie').select().order('nome').then((r) {
      if (mounted) {
        setState(() => _categorie = List<Map<String, dynamic>>.from(r));
      }
    });
  }

  Future<void> _salva() async {
    if (_nome.text.trim().isEmpty) {
      avviso(context, 'Il nome del negozio non può essere vuoto');
      return;
    }
    setState(() => occupato = true);
    try {
      await db
          .from('negozi')
          .update({
            'nome': _nome.text.trim(),
            'titolare': _titolare.text.trim(),
            'categoria_id': _categoria,
            'indirizzo': _indirizzo.text.trim(),
            'comune': _comune.text.trim(),
            'telefono': _telefono.text.trim(),
            'email': _email.text.trim(),
            ...datiPosizione,
          })
          .eq('id', widget.negozio['id']);
      posizioneCambiata = false;
      if (mounted) avviso(context, 'Dati del negozio salvati');
      widget.onSalvato();
    } catch (e) {
      if (mounted) avviso(context, e);
    } finally {
      if (mounted) setState(() => occupato = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Text(
        'Dati del negozio',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      TextField(
        controller: _nome,
        decoration: const InputDecoration(labelText: 'Nome del negozio'),
      ),
      TextField(
        controller: _titolare,
        decoration: const InputDecoration(labelText: 'Titolare'),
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
        keyboardType: TextInputType.phone,
        decoration: const InputDecoration(labelText: 'Telefono'),
      ),
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(labelText: 'Email del negozio'),
      ),
      const SizedBox(height: 16),
      ...sezionePosizione(),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: occupato ? null : _salva,
        icon: const Icon(Icons.save),
        label: const Text('Salva i dati del negozio'),
      ),
      const SizedBox(height: 24),
      GalleriaFoto(
        tabella: 'foto_negozi',
        colonna: 'negozio_id',
        id: widget.negozio['id'],
        titolo: 'Foto del negozio',
      ),
      if (widget.fotoProfiloDi != null) ...[
        const SizedBox(height: 24),
        GalleriaFoto(
          tabella: 'foto_profili',
          colonna: 'profilo_id',
          id: widget.fotoProfiloDi!,
          titolo: 'La tua foto profilo',
        ),
      ],
    ],
  );
}

// ----------------------------------------------------------------- Prodotti
class ProdottiNegozio extends StatefulWidget {
  const ProdottiNegozio({super.key, required this.negozioId});
  final String negozioId;

  @override
  State<ProdottiNegozio> createState() => _ProdottiState();
}

class _ProdottiState extends State<ProdottiNegozio> {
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
  int _giorni = 7; // durata della promozione

  /// «A tempo»: arriva a chi passa entro [_kmPassa], fino a [_massimo]
  /// notifiche o alla scadenza. Altrimenti «sul momento»: subito a tutti.
  bool _aTempo = false;
  double _kmPassa = 0.5;
  late final _tetto = TextEditingController(
    text: '${widget.crediti.clamp(1, 100)}',
  );
  int? get _massimo => int.tryParse(_tetto.text.trim());
  int? _raggiunti;
  int? _vicini;

  Map<String, dynamic> get _target => {
    'p_negozio': widget.negozio['id'],
    'p_modo': _aTempo ? 'raggio' : _modo,
    'p_raggio_km': _aTempo ? _kmPassa : _km,
    'p_comune': widget.negozio['comune'],
    'p_provincia': widget.negozio['provincia'],
    'p_regione': widget.negozio['regione'],
  };

  /// Fine dell'ultimo giorno di validità.
  DateTime _fine(int giorni) {
    final o = DateTime.now();
    return DateTime(o.year, o.month, o.day + giorni, 23, 59, 59);
  }

  String _giorno(int giorni) {
    final d = _fine(giorni);
    final data = '${d.day}/${d.month}/${d.year}';
    return switch (giorni) {
      0 => '$data (solo oggi)',
      1 => '$data (domani)',
      _ => '$data ($giorni giorni)',
    };
  }

  @override
  void initState() {
    super.initState();
    _anteprima();
  }

  @override
  void dispose() {
    _titolo.dispose();
    _testo.dispose();
    _sconto.dispose();
    _tetto.dispose();
    super.dispose();
  }

  String _kmTesto(double km) => km < 1
      ? '${(km * 1000).round()} m'
      : '${km.toStringAsFixed(1).replaceAll('.', ',')} km';

  /// Perché non si può ancora inviare, o null se è tutto a posto.
  String? get _manca {
    final raggiunti = _raggiunti;
    if (raggiunti == null) return 'Sto contando le persone in zona...';
    if (_aTempo) {
      final m = _massimo;
      if (m == null || m < 1 || m > 10000) {
        return 'Scrivi un numero massimo di notifiche tra 1 e 10000.';
      }
      if (m > widget.crediti) {
        return 'Servono $m crediti e ne hai ${widget.crediti}: abbassa il '
            'numero o compra crediti.';
      }
      return null;
    }
    if (raggiunti == 0) return 'Adesso non c\'è nessuno in zona.';
    if (raggiunti > widget.crediti) {
      return 'Servono $raggiunti crediti e ne hai ${widget.crediti}.';
    }
    return null;
  }

  Future<void> _anteprima() async {
    final chiesto = _target;
    setState(() => _raggiunti = null);
    try {
      final n = await db.rpc('anteprima_promozione', params: chiesto);
      final v = await db.rpc(
        'persone_vicine',
        params: {'p_negozio': widget.negozio['id']},
      );
      // Nel frattempo si è scelta un'altra zona: questo numero non vale più.
      if (mounted && mapEquals(chiesto, _target)) {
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
    final tetto = _aTempo ? _massimo : null;
    final subito = tetto != null && _raggiunti! > tetto ? tetto : _raggiunti!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(
          tetto == null
              ? 'Inviare «${_titolo.text}» a $subito persone per $subito crediti? '
                    'Vale fino al ${_giorno(_giorni)}.'
              : 'Avviare «${_titolo.text}»? Parte subito verso $subito persone '
                    'e poi verso chi passa, fino a $tetto notifiche o al '
                    '${_giorno(_giorni)}.\n\nMettiamo da parte $tetto crediti: '
                    'quelli non usati tornano alla scadenza.',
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
          'p_scade_il': _fine(_giorni).toUtc().toIso8601String(),
          'p_tetto': tetto,
        },
      );
      final push = await Push.inviaPromozione(id as String);
      if (mounted) {
        avviso(
          context,
          '${tetto == null ? 'Promozione inviata' : 'Promozione avviata: inviata'}'
          ' a $subito persone'
          '${push != null && push > 0 ? ' ($push notifiche sul telefono)' : ''}',
        );
      }
      _titolo.clear();
      _testo.clear();
      _sconto.clear();
      setState(() {
        _foto = null;
        _giorni = 7;
      });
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
      const SizedBox(height: 12),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: false, label: Text('Sul momento')),
          ButtonSegment(value: true, label: Text('A tempo')),
        ],
        selected: {_aTempo},
        onSelectionChanged: (s) {
          setState(() => _aTempo = s.first);
          _anteprima();
        },
      ),
      const SizedBox(height: 8),
      Text(
        _aTempo
            ? 'Arriva man mano a chi passa vicino al negozio, una volta a '
                  'persona, finché finiscono le notifiche o i giorni. Il '
                  'telefono manda la posizione ogni 15 minuti circa: chi passa '
                  'in fretta può sfuggire.'
            : 'Parte subito, una volta sola, verso tutti quelli che sono '
                  'adesso nella zona che scegli.',
        style: const TextStyle(color: Colors.black54),
      ),
      const SizedBox(height: 8),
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
      DropdownButtonFormField<int>(
        key: ValueKey(_giorni),
        initialValue: _giorni,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Valida fino al',
          helperText: 'Dopo questa data il codice QR non funziona più',
        ),
        items: [
          for (final g in const [0, 1, 2, 3, 5, 7, 10, 14, 30, 60, 90])
            DropdownMenuItem(value: g, child: Text(_giorno(g))),
        ],
        onChanged: (v) => setState(() => _giorni = v ?? 7),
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
                  fit: BoxFit.contain,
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
      if (_aTempo) ...[
        Text(
          'Arriva a chi si trova o passa entro ${_kmTesto(_kmPassa)} dal '
          'negozio.',
        ),
        Slider(
          value: _kmPassa,
          min: 0.2,
          max: 3,
          divisions: 28,
          label: _kmTesto(_kmPassa),
          onChanged: (v) => setState(() => _kmPassa = v),
          onChangeEnd: (_) => _anteprima(),
        ),
      ] else
        DropdownButtonFormField<String>(
          initialValue: _modo,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'A chi la invii'),
          items: [
            const DropdownMenuItem(
              value: 'raggio',
              child: Text('Entro un raggio dal negozio'),
            ),
            DropdownMenuItem(
              value: 'comune',
              child: Text('Tutto il comune (${widget.negozio['comune']})'),
            ),
            DropdownMenuItem(
              value: 'provincia',
              child: Text(
                'Tutta la provincia (${widget.negozio['provincia']})',
              ),
            ),
            DropdownMenuItem(
              value: 'regione',
              child: Text('Tutta la regione (${widget.negozio['regione']})'),
            ),
            const DropdownMenuItem(
              value: 'italia',
              child: Text('Tutta Italia'),
            ),
          ],
          onChanged: (v) {
            setState(() => _modo = v ?? 'raggio');
            _anteprima();
          },
        ),
      if (!_aTempo && _modo == 'raggio') ...[
        const SizedBox(height: 12),
        Text('Arriva a chi è entro ${_kmTesto(_km)} dal negozio.'),
        Slider(
          value: _km,
          min: 0.5,
          max: 10,
          divisions: 19,
          label: '${_km.toStringAsFixed(1)} km',
          onChanged: (v) => setState(() => _km = v),
          onChangeEnd: (_) => _anteprima(),
        ),
      ],
      if (_aTempo)
        TextField(
          controller: _tetto,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Numero massimo di notifiche',
            helperText:
                'Una notifica costa un credito. I crediti si mettono da parte '
                'adesso e quelli non usati tornano alla scadenza.',
            helperMaxLines: 3,
          ),
        ),
      const SizedBox(height: 12),
      Text(
        'In zona adesso: ${_raggiunti ?? '...'} persone · '
        'Crediti disponibili: ${widget.crediti}',
      ),
      if (_manca != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            _manca!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _manca == null && !_invio ? _invia : null,
        child: Text(
          _invio
              ? 'Invio in corso...'
              : _aTempo
              ? 'Avvia promozione'
              : 'Invia promozione',
        ),
      ),
    ],
  );
}

// ----------------------------------------------------------------- Storico promozioni
class StoricoPromozioni extends StatefulWidget {
  const StoricoPromozioni({
    super.key,
    required this.negozioId,
    this.admin = false,
  });
  final String negozioId;

  /// L'amministratore può anche eliminare la promozione (e la sua foto).
  final bool admin;

  @override
  State<StoricoPromozioni> createState() => _StoricoState();
}

class _StoricoState extends State<StoricoPromozioni> {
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
          '${_inCorso(p) ? 'L\'invio si ferma e i crediti non usati (${p['costo'] - _usati(p)}) tornano nel saldo.' : 'I crediti spesi non tornano indietro.'}',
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

  Future<void> _elimina(Map<String, dynamic> p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(
          'Eliminare del tutto «${p['titolo']}»? Spariscono anche le notifiche '
          'ricevute dai clienti. I punti già presi restano.',
        ),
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
    if (ok != true) return;
    try {
      await db.from('promozioni').delete().eq('id', p['id']);
      if (p['foto'] != null) {
        await db.storage.from('foto').remove([p['foto']]);
      }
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

  bool _scaduta(Map<String, dynamic> p) =>
      !DateTime.parse(p['scade_il']).isAfter(DateTime.now());

  /// Continua ad arrivare a chi passa.
  bool _inCorso(Map<String, dynamic> p) =>
      p['tetto'] != null && p['chiusa_il'] == null;

  /// Crediti già spesi: finché è in corso, «costo» sono quelli messi da parte.
  int _usati(Map<String, dynamic> p) => _inCorso(p)
      ? (p['raggiunti'] as int) * ((p['costo'] as int) ~/ (p['tetto'] as int))
      : p['costo'] as int;

  String _dove(Map<String, dynamic> p) => switch (p['modo']) {
    'raggio' => 'entro ${p['raggio_km']} km',
    'comune' => 'nel comune',
    'provincia' => 'in provincia',
    'italia' => 'in tutta Italia',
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
                            '${_usati(p)} crediti'
                            '${p['annullata'] == true
                                ? ' · ANNULLATA'
                                : _inCorso(p)
                                ? ' · IN CORSO'
                                : ''}'
                            '\n${_scaduta(p) ? 'Scaduta il' : 'Valida fino al'} '
                            '${_data(p['scade_il']).split(' ').first}'
                            '${(p['testo'] ?? '') != '' ? '\n${p['testo']}' : ''}',
                          ),
                          isThreeLine: true,
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          child: Row(
                            children: [
                              _numero(
                                '${p['raggiunti']}'
                                    '${p['tetto'] != null ? '/${p['tetto']}' : ''}',
                                'raggiunti',
                              ),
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
                        Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            children: [
                              if (p['annullata'] != true && !_scaduta(p))
                                TextButton(
                                  onPressed: () => _annulla(p),
                                  child: const Text('Annulla promozione'),
                                ),
                              if (widget.admin)
                                TextButton(
                                  onPressed: () => _elimina(p),
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.red,
                                  ),
                                  child: const Text('Elimina'),
                                ),
                            ],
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
