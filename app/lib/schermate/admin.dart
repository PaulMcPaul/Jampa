import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../push.dart';
import 'accesso.dart';
import 'foto.dart';
import 'negoziante.dart';
import 'negozio.dart';

/// Area amministratore: negozi, account e impostazioni.
/// Le funzioni e le regole del database controllano che chi le usa sia admin.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  // Aperta da una notifica: si parte dalle segnalazioni.
  final _scheda = Push.apriSegnalazioni ? 2 : 0;

  @override
  void initState() {
    super.initState();
    Push.apriSegnalazioni = false;
    Push.registra(admin: true);
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    initialIndex: _scheda,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Amministrazione'),
        actions: const [EsciButton()],
        bottom: const TabBar(
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          isScrollable: true,
          tabs: [
            Tab(text: 'Negozi'),
            Tab(text: 'Account'),
            Tab(text: 'Segnalazioni'),
            Tab(text: 'Impostazioni'),
          ],
        ),
      ),
      body: const TabBarView(
        children: [
          _ElencoNegozi(),
          _ElencoAccount(),
          _Segnalazioni(),
          _Impostazioni(),
        ],
      ),
    ),
  );
}

// ----------------------------------------------------------------- Utilità
String _data(Object? iso) {
  if (iso == null) return '';
  final d = DateTime.parse(iso as String).toLocal();
  String due(int n) => n.toString().padLeft(2, '0');
  return '${due(d.day)}/${due(d.month)}/${d.year} ${due(d.hour)}:${due(d.minute)}';
}

Future<bool> _conferma(BuildContext context, String testo, String si) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(testo),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(si),
          ),
        ],
      ),
    ) ==
    true;

/// Chiede il motivo e sospende un negozio o un account, poi manda la mail
/// standard al titolare. Restituisce false se si annulla.
Future<bool> _sospendiConMotivo(
  BuildContext context, {
  required String tabella,
  required String id,
  required String titolo,
  required String spiegazione,
}) async {
  final testo = TextEditingController();
  final motivo = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, aggiorna) => AlertDialog(
        title: Text(titolo),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(spiegazione),
              TextField(
                controller: testo,
                maxLength: 500,
                minLines: 2,
                maxLines: 5,
                onChanged: (_) => aggiorna(() {}),
                decoration: const InputDecoration(
                  labelText: 'Motivo (arriva anche per email)',
                  helperText: 'Che cosa è successo e quale regola viola',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: testo.text.trim().isEmpty
                ? null
                : () => Navigator.pop(ctx, testo.text.trim()),
            child: const Text('Sospendi'),
          ),
        ],
      ),
    ),
  );
  if (motivo == null) return false;
  await db.rpc(
    'admin_sospendi',
    params: {
      'p_tabella': tabella,
      'p_id': id,
      'p_sospeso': true,
      'p_motivo': motivo,
    },
  );
  final inviata = await Push.mailSospensione(tabella, id);
  avvisoGlobale(
    inviata
        ? 'Sospeso. Mail con il motivo inviata al titolare.'
        : 'Sospeso, ma la mail non è partita: scrivi tu al titolare.',
  );
  return true;
}

/// Prepara nella posta dell'amministratore una mail al titolare.
Future<void> _scrivi(
  BuildContext context, {
  required String email,
  required String cosa,
  required String? motivo,
}) async {
  var aperta = false;
  try {
    aperta = await launchUrl(
      Uri.parse(
        'mailto:$email?subject=${Uri.encodeComponent('Jampa: $cosa sospeso')}'
        '&body=${Uri.encodeComponent('Buongiorno,\n$cosa su Jampa è sospeso.'
        '\n\nMotivo: ${motivo ?? ''}\n\nJampa')}',
      ),
    );
  } catch (e) {
    debugPrint('Posta non aperta: $e');
  }
  if (!aperta && context.mounted) avviso(context, 'Scrivi a $email');
}

/// Toglie dallo spazio foto i file indicati (a gruppi di 100).
Future<void> _togliFoto(List<String> percorsi) async {
  for (var i = 0; i < percorsi.length; i += 100) {
    await db.storage
        .from('foto')
        .remove(percorsi.sublist(i, (i + 100).clamp(0, percorsi.length)));
  }
}

/// Riquadro per scrivere il valore esatto (crediti o punti) con una nota.
class _ImpostaValore extends StatefulWidget {
  const _ImpostaValore({
    required this.etichetta,
    required this.attuale,
    required this.onImposta,
  });
  final String etichetta;
  final int attuale;
  final Future<void> Function(int valore, String nota) onImposta;

  @override
  State<_ImpostaValore> createState() => _ImpostaValoreState();
}

class _ImpostaValoreState extends State<_ImpostaValore> {
  late final _valore = TextEditingController(text: '${widget.attuale}');
  final _nota = TextEditingController();
  bool _occupato = false;

  @override
  void didUpdateWidget(covariant _ImpostaValore old) {
    super.didUpdateWidget(old);
    if (old.attuale != widget.attuale) _valore.text = '${widget.attuale}';
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.attuale} ${widget.etichetta}',
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _valore,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: 'Nuovo saldo'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _nota,
                  decoration: InputDecoration(
                    labelText: 'Motivo (facoltativo)',
                    helperText: widget.etichetta == 'punti'
                        ? 'Il cliente lo legge nel suo storico'
                        : null,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _occupato
                ? null
                : () async {
                    final v = int.tryParse(_valore.text.trim());
                    if (v == null || v < 0) {
                      avviso(context, 'Scrivi un numero da 0 in su');
                      return;
                    }
                    setState(() => _occupato = true);
                    try {
                      await widget.onImposta(v, _nota.text.trim());
                      _nota.clear();
                    } catch (e) {
                      if (context.mounted) avviso(context, e);
                    } finally {
                      if (mounted) setState(() => _occupato = false);
                    }
                  },
            child: Text('Imposta ${widget.etichetta}'),
          ),
        ],
      ),
    ),
  );
}

// ----------------------------------------------------------------- Elenco negozi
class _ElencoNegozi extends StatefulWidget {
  const _ElencoNegozi();

  @override
  State<_ElencoNegozi> createState() => _ElencoNegoziState();
}

class _ElencoNegoziState extends State<_ElencoNegozi> {
  final _cerca = TextEditingController();
  List<Map<String, dynamic>>? _lista;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final r = await db.rpc(
        'admin_negozi',
        params: {'p_cerca': _cerca.text.trim()},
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

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _cerca,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _carica(),
          decoration: InputDecoration(
            labelText: 'Cerca per nome, comune o email del titolare',
            suffixIcon: IconButton(
              icon: const Icon(Icons.search),
              onPressed: _carica,
            ),
          ),
        ),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _carica,
          child: _lista == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  children: [
                    if (_lista!.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Text('Nessun negozio trovato'),
                      ),
                    for (final n in _lista!)
                      ListTile(
                        leading: Icon(
                          n['sospeso'] == true ? Icons.block : Icons.storefront,
                          color: n['sospeso'] == true ? Colors.red : null,
                        ),
                        title: Text(n['nome']),
                        subtitle: Text(
                          '${n['comune']} · ${n['proprietario'] ?? ''} '
                          '${n['email_proprietario'] ?? ''}\n'
                          '${n['prodotti']} prodotti · ${n['promozioni']} promozioni'
                          '${n['sospeso'] == true ? ' · SOSPESO' : ''}',
                        ),
                        isThreeLine: true,
                        trailing: Text(
                          '${n['crediti']}\ncrediti',
                          textAlign: TextAlign.center,
                        ),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  AdminNegozioPage(negozioId: n['id']),
                            ),
                          );
                          _carica();
                        },
                      ),
                  ],
                ),
        ),
      ),
    ],
  );
}

// ----------------------------------------------------------------- Scheda negozio
class AdminNegozioPage extends StatefulWidget {
  const AdminNegozioPage({super.key, required this.negozioId});
  final String negozioId;

  @override
  State<AdminNegozioPage> createState() => _AdminNegozioPageState();
}

class _AdminNegozioPageState extends State<AdminNegozioPage> {
  Map<String, dynamic>? _negozio;
  int _crediti = 0;
  List<Map<String, dynamic>> _movimenti = [];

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
            'id, proprietario_id, nome, titolare, email, telefono, categoria_id, '
            'indirizzo, comune, provincia, regione, lat, lng, sospeso, creato_il, '
            'sospeso_il, motivo_sospensione, profili!proprietario_id(email)',
          )
          .eq('id', widget.negozioId)
          .single();
      final c = await db.rpc(
        'crediti_negozio',
        params: {'p_negozio': widget.negozioId},
      ) as int?;
      final m = await db
          .from('movimenti_crediti')
          .select('tipo, crediti, euro, nota, creato_il')
          .eq('negozio_id', widget.negozioId)
          .order('creato_il', ascending: false)
          .limit(200);
      if (mounted) {
        setState(() {
          _negozio = n;
          _crediti = c ?? 0;
          _movimenti = List<Map<String, dynamic>>.from(m);
        });
      }
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _sospendi() async {
    try {
      if (_negozio!['sospeso'] == true) {
        await db.rpc(
          'admin_sospendi',
          params: {
            'p_tabella': 'negozi',
            'p_id': widget.negozioId,
            'p_sospeso': false,
          },
        );
        avvisoGlobale('Negozio riattivato: è di nuovo visibile');
      } else if (!await _sospendiConMotivo(
        context,
        tabella: 'negozi',
        id: widget.negozioId,
        titolo: 'Sospendi negozio',
        spiegazione:
            'Non sarà più visibile ai clienti e non potrà inviare promozioni '
            'né comprare crediti. Non si cancella nulla: puoi riattivarlo '
            'quando vuoi.',
      )) {
        return;
      }
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _elimina() async {
    if (!await _conferma(
      context,
      'Eliminare per sempre «${_negozio!['nome']}» con prodotti, foto, '
          'promozioni e storico crediti? L\'account del titolare resta.',
      'Elimina negozio',
    )) {
      return;
    }
    try {
      final id = widget.negozioId;
      final fn = await db
          .from('foto_negozi')
          .select('percorso')
          .eq('negozio_id', id);
      final fp = await db
          .from('foto_prodotti')
          .select('percorso, prodotti!inner(negozio_id)')
          .eq('prodotti.negozio_id', id);
      final pr = await db
          .from('promozioni')
          .select('foto')
          .eq('negozio_id', id)
          .not('foto', 'is', null);
      await db.from('negozi').delete().eq('id', id);
      await _togliFoto([
        for (final f in [...fn, ...fp]) f['percorso'] as String,
        for (final p in pr) p['foto'] as String,
      ]);
      if (mounted) {
        avviso(context, 'Negozio eliminato');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _negozio;
    if (n == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final sospeso = n['sospeso'] == true;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${n['nome']}${sospeso ? ' (sospeso)' : ''}'),
          actions: [
            IconButton(
              tooltip: 'Account del titolare',
              icon: const Icon(Icons.person),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      AdminAccountPage(profiloId: n['proprietario_id']),
                ),
              ),
            ),
            IconButton(
              tooltip: sospeso ? 'Riattiva negozio' : 'Sospendi negozio',
              icon: Icon(sospeso ? Icons.play_arrow : Icons.block),
              onPressed: _sospendi,
            ),
            IconButton(
              tooltip: 'Elimina negozio',
              icon: const Icon(Icons.delete_forever),
              onPressed: _elimina,
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: 'Dati e foto'),
              Tab(text: 'Crediti'),
              Tab(text: 'Prodotti'),
              Tab(text: 'Promozioni'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (sospeso)
              AvvisoSospeso(
                negozio: n,
                azione: TextButton.icon(
                  onPressed: () => _scrivi(
                    context,
                    email: n['profili']?['email'] ?? n['email'] ?? '',
                    cosa: 'il negozio «${n['nome']}»',
                    motivo: n['motivo_sospensione'],
                  ),
                  icon: const Icon(Icons.mail_outline),
                  label: const Text('Scrivi al negoziante'),
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  DatiNegozio(key: ValueKey(n), negozio: n, onSalvato: _carica),
                  ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      _ImpostaValore(
                        etichetta: 'crediti',
                        attuale: _crediti,
                        onImposta: (v, nota) async {
                          await db.rpc(
                            'admin_imposta_crediti',
                            params: {
                              'p_negozio': widget.negozioId,
                              'p_crediti': v,
                              'p_nota': nota,
                            },
                          );
                          await _carica();
                        },
                      ),
                      const Padding(
                        padding: EdgeInsets.fromLTRB(4, 16, 4, 4),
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
                            '${_data(m['creato_il'])} · ${m['tipo']}',
                          ),
                          trailing: Text(
                            '${(m['crediti'] as int) > 0 ? '+' : ''}${m['crediti']}',
                            style: TextStyle(
                              color: (m['crediti'] as int) < 0
                                  ? Colors.red
                                  : Colors.green,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                  ProdottiNegozio(negozioId: widget.negozioId),
                  StoricoPromozioni(negozioId: widget.negozioId, admin: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- Elenco account
class _ElencoAccount extends StatefulWidget {
  const _ElencoAccount();

  @override
  State<_ElencoAccount> createState() => _ElencoAccountState();
}

class _ElencoAccountState extends State<_ElencoAccount> {
  final _cerca = TextEditingController();
  String? _ruolo;
  List<Map<String, dynamic>>? _lista;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final r = await db.rpc(
        'admin_account',
        params: {'p_cerca': _cerca.text.trim(), 'p_ruolo': _ruolo},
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

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: TextField(
          controller: _cerca,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _carica(),
          decoration: InputDecoration(
            labelText: 'Cerca per nome o email',
            suffixIcon: IconButton(
              icon: const Icon(Icons.search),
              onPressed: _carica,
            ),
          ),
        ),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final r in const [
            (null, 'Tutti'),
            ('utente', 'Utenti'),
            ('negoziante', 'Negozianti'),
            ('admin', 'Admin'),
          ])
            ChoiceChip(
              label: Text(r.$2),
              selected: _ruolo == r.$1,
              onSelected: (_) {
                setState(() => _ruolo = r.$1);
                _carica();
              },
            ),
        ],
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _carica,
          child: _lista == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  children: [
                    if (_lista!.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Text('Nessun account trovato'),
                      ),
                    for (final a in _lista!)
                      ListTile(
                        leading: Icon(
                          a['sospeso'] == true
                              ? Icons.block
                              : switch (a['ruolo']) {
                                  'admin' => Icons.admin_panel_settings,
                                  'negoziante' => Icons.storefront,
                                  _ => Icons.person,
                                },
                          color: a['sospeso'] == true ? Colors.red : null,
                        ),
                        title: Text(
                          (a['nome'] ?? '') == ''
                              ? a['email'] ?? ''
                              : a['nome'],
                        ),
                        subtitle: Text(
                          '${a['email'] ?? ''}\n${a['ruolo']}'
                          '${a['ruolo'] == 'utente' ? ' · ${a['punti']} punti' : ''}'
                          '${a['ruolo'] == 'negoziante' ? ' · ${a['negozi']} negozi' : ''}'
                          '${a['sospeso'] == true ? ' · SOSPESO' : ''}',
                        ),
                        isThreeLine: true,
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  AdminAccountPage(profiloId: a['id']),
                            ),
                          );
                          _carica();
                        },
                      ),
                  ],
                ),
        ),
      ),
    ],
  );
}

// ----------------------------------------------------------------- Scheda account
class AdminAccountPage extends StatefulWidget {
  const AdminAccountPage({super.key, required this.profiloId});
  final String profiloId;

  @override
  State<AdminAccountPage> createState() => _AdminAccountPageState();
}

class _AdminAccountPageState extends State<AdminAccountPage> {
  Map<String, dynamic>? _profilo;
  int _punti = 0;
  List<Map<String, dynamic>> _movimenti = [];
  List<Map<String, dynamic>> _negozi = [];
  final _nome = TextEditingController();

  bool get _sonoIo => widget.profiloId == db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final p = await db
          .from('profili')
          .select(
            'id, nome, email, ruolo, sospeso, creato_il, sospeso_il, '
            'motivo_sospensione',
          )
          .eq('id', widget.profiloId)
          .single();
      final m = await db
          .from('movimenti_punti')
          .select('punti, motivo, creato_il')
          .eq('utente_id', widget.profiloId)
          .order('creato_il', ascending: false)
          .limit(200);
      final n = await db
          .from('negozi')
          .select('id, nome, comune, sospeso')
          .eq('proprietario_id', widget.profiloId)
          .order('nome');
      final movimenti = List<Map<String, dynamic>>.from(m);
      // Il saldo si calcola su tutti i movimenti, non solo sugli ultimi 200
      final tot =
          await db
                  .from('saldo_punti')
                  .select('punti')
                  .eq('utente_id', widget.profiloId)
                  .maybeSingle()
              as Map?;
      if (mounted) {
        setState(() {
          _profilo = p;
          _nome.text = p['nome'] ?? '';
          _movimenti = movimenti;
          _punti = (tot?['punti'] as int?) ?? 0;
          _negozi = List<Map<String, dynamic>>.from(n);
        });
      }
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _azione(Future<void> Function() fai, [String? ok]) async {
    try {
      await fai();
      if (ok != null && mounted) avviso(context, ok);
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _sospendi() async {
    try {
      if (_profilo!['sospeso'] == true) {
        await db.rpc(
          'admin_sospendi',
          params: {
            'p_tabella': 'profili',
            'p_id': widget.profiloId,
            'p_sospeso': false,
          },
        );
        avvisoGlobale('Account riattivato');
      } else if (!await _sospendiConMotivo(
        context,
        tabella: 'profili',
        id: widget.profiloId,
        titolo: 'Sospendi account',
        spiegazione:
            'Non potrà più entrare in Jampa finché non lo riattivi.'
            '${_negozi.isEmpty ? '' : ' Il suo negozio resta visibile: per '
                      'nasconderlo sospendi anche il negozio.'}',
      )) {
        return;
      }
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _elimina() async {
    if (!await _conferma(
      context,
      'Eliminare per sempre l\'account ${_profilo!['email']}? '
          'Spariscono anche i suoi negozi, prodotti, foto, promozioni e punti.',
      'Elimina account',
    )) {
      return;
    }
    try {
      final foto = await db.rpc(
        'admin_foto_account',
        params: {'p_profilo': widget.profiloId},
      );
      await db.rpc(
        'admin_elimina_account',
        params: {'p_profilo': widget.profiloId},
      );
      await _togliFoto([for (final f in foto as List) f as String]);
      if (mounted) {
        avviso(context, 'Account eliminato');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _profilo;
    if (p == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final sospeso = p['sospeso'] == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(p['email'] ?? 'Account'),
        actions: [
          if (!_sonoIo)
            IconButton(
              tooltip: sospeso ? 'Riattiva account' : 'Sospendi account',
              icon: Icon(sospeso ? Icons.play_arrow : Icons.block),
              onPressed: _sospendi,
            ),
          if (!_sonoIo)
            IconButton(
              tooltip: 'Elimina account',
              icon: const Icon(Icons.delete_forever),
              onPressed: _elimina,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (sospeso)
            Card(
              color: const Color(0xFFFFEBEE),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Account SOSPESO${p['sospeso_il'] == null ? '' : ' dal ${_data(p['sospeso_il'])}'}: '
                  'non può entrare nell\'app.'
                  '${p['motivo_sospensione'] == null ? '' : '\nMotivo: ${p['motivo_sospensione']}'}',
                ),
              ),
            ),
          Text('Iscritto il ${_data(p['creato_il'])}'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nome,
                  decoration: const InputDecoration(
                    labelText: 'Nome e cognome',
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Salva nome',
                icon: const Icon(Icons.save),
                onPressed: () => _azione(
                  () => db
                      .from('profili')
                      .update({'nome': _nome.text.trim()})
                      .eq('id', widget.profiloId),
                  'Nome salvato',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey(p['ruolo']),
            initialValue: p['ruolo'],
            decoration: const InputDecoration(labelText: 'Ruolo'),
            items: const [
              DropdownMenuItem(value: 'utente', child: Text('Utente')),
              DropdownMenuItem(value: 'negoziante', child: Text('Negoziante')),
              DropdownMenuItem(value: 'admin', child: Text('Amministratore')),
            ],
            onChanged: _sonoIo
                ? null
                : (v) async {
                    if (v == null || v == p['ruolo']) return;
                    if (!await _conferma(
                      context,
                      'Cambiare il ruolo in «$v»?'
                          '${p['ruolo'] == 'utente' ? ' Le sue preferenze di notifica si azzerano.' : ''}',
                      'Cambia',
                    )) {
                      setState(() {});
                      return;
                    }
                    await _azione(
                      () => db.rpc(
                        'admin_ruolo',
                        params: {'p_profilo': widget.profiloId, 'p_ruolo': v},
                      ),
                      'Ruolo cambiato',
                    );
                  },
          ),
          if (_negozi.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'Negozi',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            for (final n in _negozi)
              ListTile(
                leading: const Icon(Icons.storefront),
                title: Text(n['nome']),
                subtitle: Text(
                  '${n['comune']}${n['sospeso'] == true ? ' · SOSPESO' : ''}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AdminNegozioPage(negozioId: n['id']),
                    ),
                  );
                  _carica();
                },
              ),
          ],
          const SizedBox(height: 16),
          GalleriaFoto(
            tabella: 'foto_profili',
            colonna: 'profilo_id',
            id: widget.profiloId,
            titolo: 'Foto profilo',
          ),
          const SizedBox(height: 16),
          _ImpostaValore(
            etichetta: 'punti',
            attuale: _punti,
            onImposta: (v, nota) async {
              await db.rpc(
                'admin_imposta_punti',
                params: {
                  'p_utente': widget.profiloId,
                  'p_punti': v,
                  'p_nota': nota,
                },
              );
              await _carica();
            },
          ),
          if (_movimenti.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 16, 4, 4),
              child: Text(
                'Movimenti punti',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          for (final m in _movimenti)
            ListTile(
              dense: true,
              title: Text(m['motivo']),
              subtitle: Text(_data(m['creato_il'])),
              trailing: Text(
                '${(m['punti'] as int) > 0 ? '+' : ''}${m['punti']}',
                style: TextStyle(
                  color: (m['punti'] as int) < 0 ? Colors.red : Colors.green,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- Segnalazioni
const _esiti = [
  'Contenuto rimosso',
  'Avviso al negozio',
  'Negozio sospeso',
  'Negozio eliminato',
  'Nessuna violazione',
];

/// Segnalazioni arrivate con il tasto «Segnala»: da gestire e storico.
class _Segnalazioni extends StatefulWidget {
  const _Segnalazioni();

  @override
  State<_Segnalazioni> createState() => _SegnalazioniState();
}

class _SegnalazioniState extends State<_Segnalazioni> {
  List<Map<String, dynamic>>? _lista;
  bool _storico = false;

  @override
  void initState() {
    super.initState();
    Push.arrivate.addListener(_carica);
    _carica();
  }

  @override
  void dispose() {
    Push.arrivate.removeListener(_carica);
    super.dispose();
  }

  Future<void> _carica() async {
    final storico = _storico;
    try {
      final tutte = db
          .from('segnalazioni')
          .select(
            'id, negozio_id, negozio_nome, cosa, motivo, testo, email, '
            'creata_il, gestita_il, esito, profili(nome, email)',
          );
      final r = await (storico
          ? tutte
                .not('gestita_il', 'is', null)
                .order('gestita_il', ascending: false)
                .limit(500)
          : tutte
                .isFilter('gestita_il', null)
                .order('creata_il', ascending: false)
                .limit(500));
      if (mounted && storico == _storico) {
        setState(() => _lista = List<Map<String, dynamic>>.from(r));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _lista ??= []);
        avviso(context, e);
      }
    }
  }

  /// Con un esito passa nello storico; con null torna da gestire.
  Future<void> _salva(Map<String, dynamic> s, String? esito) async {
    try {
      await db.rpc(
        'admin_segnalazione_gestita',
        params: {'p_id': s['id'], 'p_esito': esito},
      );
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _chiudi(Map<String, dynamic> s) async {
    final esito = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Com\'è finita?'),
        children: [
          for (final e in _esiti)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, e),
              child: Text(e),
            ),
        ],
      ),
    );
    if (esito != null) await _salva(s, esito);
  }

  Widget _riga(Map<String, dynamic> s) {
    final autore = s['profili'] as Map?;
    final email = autore?['email'] ?? s['email'];
    return ListTile(
      leading: Icon(Icons.flag, color: _storico ? Colors.grey : Colors.red),
      title: Text('${s['negozio_nome'] ?? 'Negozio'}: ${s['motivo']}'),
      subtitle: Text(
        [
          if (s['cosa'] != null) s['cosa'],
          if (s['testo'] != null) s['testo'],
          'Ricevuta il ${_data(s['creata_il'])}',
          if (email != null) 'Da $email',
          if (_storico) 'Chiusa il ${_data(s['gestita_il'])}: ${s['esito']}',
          if (s['negozio_id'] == null) 'Il negozio non esiste più',
        ].join('\n'),
      ),
      trailing: _storico
          ? TextButton(
              onPressed: () => _salva(s, null),
              child: const Text('Riapri'),
            )
          : TextButton(
              onPressed: () => _chiudi(s),
              child: const Text('Chiudi'),
            ),
      onTap: s['negozio_id'] == null
          ? null
          : () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AdminNegozioPage(negozioId: s['negozio_id']),
                ),
              );
              _carica();
            },
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Da gestire')),
            ButtonSegment(value: true, label: Text('Storico')),
          ],
          selected: {_storico},
          onSelectionChanged: (v) {
            setState(() {
              _storico = v.first;
              _lista = null;
            });
            _carica();
          },
        ),
      ),
      Expanded(
        child: _lista == null
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _carica,
                child: ListView(
                  children: [
                    if (_lista!.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          _storico
                              ? 'Nessuna segnalazione chiusa'
                              : 'Nessuna segnalazione da gestire',
                        ),
                      ),
                    for (final s in _lista!) _riga(s),
                  ],
                ),
              ),
      ),
    ],
  );
}

// ----------------------------------------------------------------- Impostazioni
class _Impostazioni extends StatefulWidget {
  const _Impostazioni();

  @override
  State<_Impostazioni> createState() => _ImpostazioniState();
}

class _ImpostazioniState extends State<_Impostazioni> {
  List<Map<String, dynamic>> _valori = [];
  List<Map<String, dynamic>> _premi = [];

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final v = await db.from('impostazioni').select().order('chiave');
      final p = await db.from('premi').select().order('punti');
      if (mounted) {
        setState(() {
          _valori = List<Map<String, dynamic>>.from(v);
          _premi = List<Map<String, dynamic>>.from(p);
        });
      }
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _modificaValore(Map<String, dynamic> v) async {
    final c = TextEditingController(text: '${v['valore']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(v['descrizione'] ?? v['chiave']),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    final n = int.tryParse(c.text.trim());
    if (ok != true) return;
    if (n == null || n < 0) {
      if (mounted) avviso(context, 'Scrivi un numero da 0 in su');
      return;
    }
    try {
      await db
          .from('impostazioni')
          .update({'valore': n})
          .eq('chiave', v['chiave']);
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _premio([Map<String, dynamic>? p]) async {
    final fatto = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SchedaPremio(p),
    );
    if (fatto == true) await _carica();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _carica,
    child: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Padding(
          padding: EdgeInsets.all(4),
          child: Text(
            'Regole di crediti, punti e sponsorizzati (tocca per cambiare)',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        for (final v in _valori)
          ListTile(
            title: Text(v['descrizione'] ?? v['chiave']),
            trailing: Text(
              '${v['valore']}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            onTap: () => _modificaValore(v),
          ),
        const Divider(),
        Row(
          children: [
            const Expanded(
              child: Padding(
                padding: EdgeInsets.all(4),
                child: Text(
                  'Premi per i punti',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => _premio(),
              icon: const Icon(Icons.add),
              label: const Text('Premio'),
            ),
          ],
        ),
        for (final p in _premi)
          ListTile(
            leading: p['foto'] == null
                ? const SizedBox(width: 56, child: Icon(Icons.card_giftcard))
                : fotoOVuoto(p['foto'], larghezza: 56, altezza: 56),
            title: Text(p['nome']),
            subtitle: p['attivo'] == true
                ? null
                : const Text('Nascosto agli utenti'),
            trailing: Text('${p['punti']} punti'),
            onTap: () => _premio(p),
          ),
      ],
    ),
  );
}

/// Riquadro per creare o modificare un premio: foto, nome, punti, visibilità.
/// Resta aperto se qualcosa va storto, così non si perde quanto scritto.
class _SchedaPremio extends StatefulWidget {
  const _SchedaPremio(this.premio);
  final Map<String, dynamic>? premio;

  @override
  State<_SchedaPremio> createState() => _SchedaPremioState();
}

class _SchedaPremioState extends State<_SchedaPremio> {
  late final _nome = TextEditingController(text: widget.premio?['nome'] ?? '');
  late final _punti = TextEditingController(
    text: '${widget.premio?['punti'] ?? ''}',
  );
  late bool _attivo = widget.premio?['attivo'] != false;

  /// Foto già salvata; diventa null se l'amministratore la toglie.
  late String? _foto = widget.premio?['foto'];
  XFile? _nuova;
  Uint8List? _anteprima;
  bool _occupato = false;
  String? _errore;

  @override
  void dispose() {
    _nome.dispose();
    _punti.dispose();
    super.dispose();
  }

  Future<void> _scegli() async {
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (f == null) return;
      final byte = await f.readAsBytes();
      if (!mounted) return;
      setState(() {
        _nuova = f;
        _anteprima = byte;
        _errore = null;
      });
    } catch (e) {
      if (mounted) setState(() => _errore = messaggioErrore(e));
    }
  }

  Future<void> _esegui(Future<void> Function() azione) async {
    setState(() {
      _occupato = true;
      _errore = null;
    });
    try {
      await azione();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _occupato = false;
          _errore = messaggioErrore(e);
        });
      }
    }
  }

  Future<void> _salva() => _esegui(() async {
    final n = int.tryParse(_punti.text.trim());
    if (_nome.text.trim().isEmpty || n == null || n <= 0) {
      throw 'Scrivi nome e punti (più di 0)';
    }
    final p = widget.premio;
    final vecchia = p?['foto'] as String?;
    final caricata = _nuova == null ? null : await caricaFoto(_nuova!);
    final foto = caricata ?? _foto;
    final dati = {
      'nome': _nome.text.trim(),
      'punti': n,
      'attivo': _attivo,
      if (foto != vecchia) 'foto': foto,
    };
    try {
      if (p == null) {
        await db.from('premi').insert(dati);
      } else {
        await db.from('premi').update(dati).eq('id', p['id']);
      }
    } catch (_) {
      if (caricata != null) await _togliFile(caricata);
      rethrow;
    }
    if (vecchia != null && foto != vecchia) await _togliFile(vecchia);
  });

  Future<void> _elimina() => _esegui(() async {
    final p = widget.premio!;
    await db.from('premi').delete().eq('id', p['id']);
    if (p['foto'] != null) await _togliFile(p['foto']);
  });

  /// Il premio è già a posto: se il file resta nello spazio foto non è un
  /// errore da mostrare.
  Future<void> _togliFile(String percorso) async {
    try {
      await _togliFoto([percorso]);
    } catch (e) {
      debugPrint('Foto del premio non eliminata: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final conFoto = _anteprima != null || _foto != null;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.premio == null ? 'Nuovo premio' : 'Modifica premio'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_anteprima != null)
            Container(
              height: 180,
              color: Colors.white,
              child: Image.memory(_anteprima!, fit: BoxFit.contain),
            )
          else if (_foto != null)
            fotoOVuoto(_foto, altezza: 180),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                onPressed: _occupato ? null : _scegli,
                icon: const Icon(Icons.add_a_photo),
                label: Text(conFoto ? 'Cambia foto' : 'Aggiungi una foto'),
              ),
              if (conFoto)
                TextButton.icon(
                  onPressed: _occupato
                      ? null
                      : () => setState(() {
                          _nuova = null;
                          _anteprima = null;
                          _foto = null;
                        }),
                  icon: const Icon(Icons.close),
                  label: const Text('Togli foto'),
                ),
            ],
          ),
          TextField(
            controller: _nome,
            decoration: const InputDecoration(labelText: 'Nome'),
          ),
          TextField(
            controller: _punti,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Punti'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Visibile agli utenti'),
            value: _attivo,
            onChanged: (v) => setState(() => _attivo = v),
          ),
          if (_errore != null)
            Text(
              _errore!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_occupato) const LinearProgressIndicator(),
        ],
      ),
      actions: [
        if (widget.premio != null)
          TextButton(
            onPressed: _occupato ? null : _elimina,
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Elimina'),
          ),
        TextButton(
          onPressed: _occupato ? null : () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: _occupato ? null : _salva,
          child: const Text('Salva'),
        ),
      ],
    );
  }
}
