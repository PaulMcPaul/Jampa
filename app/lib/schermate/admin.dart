import 'package:material_ui/material_ui.dart';

import '../main.dart';
import 'accesso.dart';
import 'foto.dart';
import 'negoziante.dart';

/// Area amministratore: negozi, account e impostazioni.
/// Le funzioni e le regole del database controllano che chi le usa sia admin.
class AdminPage extends StatelessWidget {
  const AdminPage({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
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
                  decoration: const InputDecoration(
                    labelText: 'Motivo (facoltativo)',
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
            'indirizzo, comune, provincia, regione, lat, lng, sospeso, creato_il',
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
      await db.rpc(
        'admin_sospendi',
        params: {
          'p_tabella': 'negozi',
          'p_id': widget.negozioId,
          'p_sospeso': _negozio!['sospeso'] != true,
        },
      );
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
        body: TabBarView(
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
                    subtitle: Text('${_data(m['creato_il'])} · ${m['tipo']}'),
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
          .select('id, nome, email, ruolo, sospeso, creato_il')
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
              onPressed: () => _azione(
                () => db.rpc(
                  'admin_sospendi',
                  params: {
                    'p_tabella': 'profili',
                    'p_id': widget.profiloId,
                    'p_sospeso': !sospeso,
                  },
                ),
                sospeso ? 'Account riattivato' : 'Account sospeso',
              ),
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
            const Card(
              color: Color(0xFFFFEBEE),
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text('Account SOSPESO: non può entrare nell\'app.'),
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

// ----------------------------------------------------------------- Impostazioni
/// Segnalazioni arrivate con il tasto «Segnala»: da gestire in alto.
class _Segnalazioni extends StatefulWidget {
  const _Segnalazioni();

  @override
  State<_Segnalazioni> createState() => _SegnalazioniState();
}

class _SegnalazioniState extends State<_Segnalazioni> {
  List<Map<String, dynamic>>? _lista;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final r = await db
          .from('segnalazioni')
          .select(
            'id, negozio_id, motivo, testo, email, creata_il, gestita_il, '
            'negozi(nome), prodotti(nome), promozioni(titolo)',
          )
          .order('gestita_il', ascending: false, nullsFirst: true)
          .order('creata_il', ascending: false)
          .limit(200);
      if (mounted) {
        setState(() => _lista = List<Map<String, dynamic>>.from(r));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _lista ??= []);
        avviso(context, e);
      }
    }
  }

  Future<void> _gestita(Map<String, dynamic> s, bool gestita) async {
    try {
      await db.rpc(
        'admin_segnalazione_gestita',
        params: {'p_id': s['id'], 'p_gestita': gestita},
      );
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => _lista == null
      ? const Center(child: CircularProgressIndicator())
      : RefreshIndicator(
          onRefresh: _carica,
          child: ListView(
            children: [
              if (_lista!.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Nessuna segnalazione'),
                ),
              for (final s in _lista!)
                ListTile(
                  leading: Icon(
                    Icons.flag,
                    color: s['gestita_il'] == null ? Colors.red : Colors.grey,
                  ),
                  title: Text('${s['negozi']?['nome'] ?? ''}: ${s['motivo']}'),
                  subtitle: Text(
                    [
                      if (s['prodotti'] != null)
                        'Prodotto: ${s['prodotti']['nome']}',
                      if (s['promozioni'] != null)
                        'Promozione: ${s['promozioni']['titolo']}',
                      if (s['testo'] != null) s['testo'],
                      [
                        _data(s['creata_il']),
                        if (s['email'] != null) s['email'],
                      ].join(' · '),
                    ].join('\n'),
                  ),
                  trailing: Checkbox(
                    semanticLabel: 'Gestita',
                    value: s['gestita_il'] != null,
                    onChanged: (v) => _gestita(s, v == true),
                  ),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            AdminNegozioPage(negozioId: s['negozio_id']),
                      ),
                    );
                    _carica();
                  },
                ),
            ],
          ),
        );
}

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
    final nome = TextEditingController(text: p?['nome'] ?? '');
    final punti = TextEditingController(text: p == null ? '' : '${p['punti']}');
    var attivo = p?['attivo'] != false;
    final esito = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, aggiorna) => AlertDialog(
          title: Text(p == null ? 'Nuovo premio' : 'Modifica premio'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nome,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              TextField(
                controller: punti,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Punti'),
              ),
              SwitchListTile(
                title: const Text('Visibile agli utenti'),
                value: attivo,
                onChanged: (v) => aggiorna(() => attivo = v),
              ),
            ],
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
        await db.from('premi').delete().eq('id', p!['id']);
      } else {
        final n = int.tryParse(punti.text.trim());
        if (nome.text.trim().isEmpty || n == null || n <= 0) {
          throw 'Scrivi nome e punti (più di 0)';
        }
        final dati = {'nome': nome.text.trim(), 'punti': n, 'attivo': attivo};
        if (p == null) {
          await db.from('premi').insert(dati);
        } else {
          await db.from('premi').update(dati).eq('id', p['id']);
        }
      }
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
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
            leading: Icon(
              p['attivo'] == true ? Icons.card_giftcard : Icons.visibility_off,
            ),
            title: Text(p['nome']),
            trailing: Text('${p['punti']} punti'),
            onTap: () => _premio(p),
          ),
      ],
    ),
  );
}
