import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../posizione.dart';
import '../privacy.dart';
import '../push.dart';
import 'accesso.dart';
import 'foto.dart';
import 'negozio.dart';
import 'segnala.dart';

class UtentePage extends StatefulWidget {
  const UtentePage({super.key});

  @override
  State<UtentePage> createState() => _UtentePageState();
}

class _UtentePageState extends State<UtentePage> {
  @override
  void initState() {
    super.initState();
    _attiva();
  }

  /// Posizione (anche in secondo piano) e notifiche push, se l'utente le vuole.
  Future<void> _attiva() async {
    try {
      final pref = await db
          .from('preferenze_utente')
          .select('notifiche')
          .eq('utente_id', db.auth.currentUser!.id)
          .maybeSingle();
      if (pref == null || pref['notifiche'] == false) return;
      if (!mounted) return;
      if (!await avvisoPosizione(context)) {
        // Senza posizione le promozioni vicine non funzionano: le spegniamo
        // (e il database cancella subito la posizione salvata).
        await db
            .from('preferenze_utente')
            .update({'notifiche': false})
            .eq('utente_id', db.auth.currentUser!.id);
        if (mounted) {
          avviso(
            context,
            'Promozioni vicine spente. Le riaccendi dal Profilo.',
          );
        }
        return;
      }
      await Push.registra();
      await Posizione.avvia();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Jampa'),
        actions: const [PrivacyButton(), EsciButton()],
        bottom: const TabBar(
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(text: 'Promozioni'),
            Tab(text: 'Negozi'),
            Tab(text: 'Punti'),
            Tab(text: 'Profilo'),
          ],
        ),
      ),
      body: const TabBarView(
        children: [_Ricevute(), NegoziVicini(), _Punti(), _Preferenze()],
      ),
    ),
  );
}

// ----------------------------------------------------------------- Promozioni ricevute
class _Ricevute extends StatefulWidget {
  const _Ricevute();

  @override
  State<_Ricevute> createState() => _RicevuteState();
}

class _RicevuteState extends State<_Ricevute> {
  List<Map<String, dynamic>> _lista = [];

  @override
  void initState() {
    super.initState();
    _carica();
    Push.arrivate.addListener(_carica);
  }

  @override
  void dispose() {
    Push.arrivate.removeListener(_carica);
    super.dispose();
  }

  Future<void> _carica() async {
    final r = await db
        .from('notifiche')
        .select(
          'id, stato, codice_qr, acquisto_il, creata_il, '
          // inner: i negozi sospesi non si vedono, e nemmeno le loro promozioni
          'promozioni!inner(id, titolo, testo, sconto, foto, annullata, scade_il, '
          'negozi!inner(id, nome, telefono, lat, lng))',
        )
        .eq('utente_id', db.auth.currentUser!.id)
        .order('creata_il', ascending: false);
    if (mounted) setState(() => _lista = List<Map<String, dynamic>>.from(r));
  }

  static DateTime _fine(Map p) => DateTime.parse(p['scade_il']).toLocal();

  static bool _scaduta(Map p) => !_fine(p).isAfter(DateTime.now());

  static String _scadenza(Map p) {
    final d = _fine(p);
    return '${d.day}/${d.month}/${d.year}';
  }

  Future<void> _apri(Map<String, dynamic> n) async {
    await db.rpc('apri_notifica', params: {'p_notifica': n['id']});
    final p = n['promozioni'] as Map<String, dynamic>;
    final s = p['negozi'] as Map<String, dynamic>;
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p['titolo']),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (p['foto'] != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      urlFoto(p['foto']),
                      height: 180,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              Text(
                '${s['nome']}${p['sconto'] != null ? ' · -${p['sconto']}%' : ''}',
              ),
              if (p['testo'] != null) Text(p['testo']),
              Text('Valida fino al ${_scadenza(p)}'),
              const SizedBox(height: 16),
              const Text('Mostra questo QR in cassa: guadagni 10 punti.'),
              SizedBox(
                width: 220,
                height: 220,
                child: QrImageView(data: 'JAMPA:${n['codice_qr']}'),
              ),
              Text(
                n['codice_qr'],
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              TextButton(
                onPressed: () => segnala(
                  ctx,
                  negozioId: s['id'] as String,
                  promozioneId: p['id'] as String?,
                  cosa: 'la promozione',
                ),
                child: const Text('Segnala', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => NegozioPage(negozioId: s['id']),
                ),
              );
            },
            child: const Text('Vedi negozio'),
          ),
          if (s['telefono'] != null && s['telefono'] != '')
            TextButton(
              onPressed: () => chiama(s['telefono']),
              child: const Text('Chiama'),
            ),
          FilledButton(
            onPressed: () async {
              await db.rpc(
                'apri_notifica',
                params: {'p_notifica': n['id'], 'p_portami': true},
              );
              await launchUrl(
                Uri.parse(
                  'https://www.google.com/maps/dir/?api=1&destination=${s['lat']},${s['lng']}',
                ),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('Portami al negozio'),
          ),
        ],
      ),
    );
    _carica();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _carica,
    child: _lista.isEmpty
        ? ListView(
            children: const [
              Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Ancora nessuna promozione. Tieni l\'app attiva vicino ai negozi!',
                ),
              ),
            ],
          )
        : ListView(
            children: [
              for (final n in _lista)
                ListTile(
                  leading: n['promozioni']['foto'] != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: fotoOVuoto(
                            n['promozioni']['foto'],
                            larghezza: 48,
                            altezza: 48,
                          ),
                        )
                      : Icon(
                          n['stato'] == 'nuova'
                              ? Icons.mark_email_unread
                              : Icons.drafts,
                        ),
                  title: Text(
                    n['promozioni']['titolo'],
                    style: TextStyle(
                      fontWeight: n['stato'] == 'nuova'
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  subtitle: Text(
                    '${n['promozioni']['negozi']['nome']}\n'
                    '${_scaduta(n['promozioni']) ? 'Scaduta il' : 'Valida fino al'} '
                    '${_scadenza(n['promozioni'])}',
                  ),
                  trailing: n['acquisto_il'] != null
                      ? const Text('+10 punti')
                      : null,
                  enabled:
                      n['promozioni']['annullata'] != true &&
                      !_scaduta(n['promozioni']),
                  onTap: () => _apri(n),
                ),
            ],
          ),
  );
}

// ----------------------------------------------------------------- Punti
class _Punti extends StatelessWidget {
  const _Punti();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: Future.wait([
      db.from('saldo_punti').select('punti').maybeSingle(),
      db.from('premi').select('nome, punti').order('punti'),
    ]),
    builder: (context, snap) {
      if (!snap.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final saldo = (snap.data![0] as Map?)?['punti'] ?? 0;
      final premi = snap.data![1] as List;
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            '$saldo punti',
            style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold),
          ),
          const Text(
            '1 punto quando apri una notifica (max 5 al giorno), 10 quando compri con il QR.',
          ),
          const SizedBox(height: 24),
          if (premi.isNotEmpty) ...[
            const Text(
              'Premi',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const Text('In arrivo, non ancora richiedibili'),
          ],
          // Sempre con il lucchetto: i premi non si possono ancora ritirare.
          for (final p in premi)
            ListTile(
              title: Text(p['nome']),
              trailing: Text('${p['punti']} punti'),
              leading: const Icon(Icons.lock_outline),
            ),
        ],
      );
    },
  );
}

// ----------------------------------------------------------------- Preferenze
class _Preferenze extends StatefulWidget {
  const _Preferenze();

  @override
  State<_Preferenze> createState() => _PreferenzeState();
}

class _PreferenzeState extends State<_Preferenze> {
  Map<String, dynamic>? _pref;
  List<Map<String, dynamic>> _categorie = [];
  Set<int> _scelte = {};
  bool _soloAperta = false; // Android senza «Consenti sempre»

  String get _io => db.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    final pref = await db
        .from('preferenze_utente')
        .select('tutte_categorie, notifiche, dalle, alle')
        .eq('utente_id', _io)
        .maybeSingle();
    final cat = await db.from('categorie').select().order('nome');
    final mie = await db
        .from('categorie_utente')
        .select('categoria_id')
        .eq('utente_id', _io);
    final soloAperta = await Posizione.daProporreSempre(insisti: true);
    if (mounted) {
      setState(() {
        _soloAperta = soloAperta;
        // Se manca la riga (account cambiato a mano) mostriamo i valori di partenza.
        _pref =
            pref ??
            {
              'tutte_categorie': true,
              'notifiche': true,
              'dalle': '00:00:00',
              'alle': '23:59:00',
            };
        _categorie = List<Map<String, dynamic>>.from(cat);
        _scelte = {for (final m in mie) m['categoria_id'] as int};
      });
    }
  }

  Future<void> _salva(Map<String, dynamic> cambi) async {
    setState(() => _pref!.addAll(cambi));
    try {
      await db.from('preferenze_utente').update(cambi).eq('utente_id', _io);
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  /// Accende le promozioni vicine (avviso, permessi, notifiche, posizione).
  Future<void> _accendi() async {
    if (!await avvisoPosizione(context, insisti: true)) return;
    if (_pref!['notifiche'] != true) await _salva({'notifiche': true});
    try {
      await Push.registra();
      await Posizione.avvia(insisti: true);
    } catch (e) {
      if (mounted) avviso(context, e);
    }
    final soloAperta = await Posizione.daProporreSempre(insisti: true);
    if (mounted) setState(() => _soloAperta = soloAperta);
  }

  Future<void> _spegni() async {
    await _salva({'notifiche': false});
    try {
      await Posizione.ferma();
      await Push.cancella();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _categoria(int id, bool si) async {
    setState(() => si ? _scelte.add(id) : _scelte.remove(id));
    try {
      if (si) {
        await db.from('categorie_utente').insert({
          'utente_id': _io,
          'categoria_id': id,
        });
      } else {
        await db
            .from('categorie_utente')
            .delete()
            .eq('utente_id', _io)
            .eq('categoria_id', id);
      }
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _pref;
    if (p == null) return const Center(child: CircularProgressIndicator());
    final tutte = p['tutte_categorie'] == true;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GalleriaFoto(
          tabella: 'foto_profili',
          colonna: 'profilo_id',
          id: _io,
          titolo: 'Le tue foto profilo',
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          title: const Text('Ricevi notifiche'),
          subtitle: const Text(
            'Jampa usa la posizione, anche con l\'app chiusa se scegli '
            '«Consenti sempre», per avvisarti delle promozioni vicine. '
            'Spegnendo, la posizione salvata viene cancellata subito.',
          ),
          value: p['notifiche'] == true,
          onChanged: (v) => v ? _accendi() : _spegni(),
        ),
        if (p['notifiche'] == true && _soloAperta)
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Ora le ricevi solo se apri Jampa spesso'),
            subtitle: const Text(
              'Per riceverle anche con l\'app chiusa tocca qui e scegli '
              '«Consenti sempre».',
            ),
            onTap: _accendi,
          ),
        ListTile(
          title: const Text('Orario'),
          subtitle: Text(
            'dalle ${p['dalle'].toString().substring(0, 5)} alle ${p['alle'].toString().substring(0, 5)}',
          ),
        ),
        SwitchListTile(
          title: const Text('Qualsiasi categoria'),
          value: tutte,
          onChanged: (v) => _salva({'tutte_categorie': v}),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final c in _categorie)
              FilterChip(
                label: Text(c['nome']),
                selected: tutte || _scelte.contains(c['id']),
                onSelected: tutte ? null : (v) => _categoria(c['id'] as int, v),
              ),
          ],
        ),
      ],
    );
  }
}
