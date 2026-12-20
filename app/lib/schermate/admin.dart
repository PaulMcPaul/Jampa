import 'package:material_ui/material_ui.dart';

import '../main.dart';
import 'accesso.dart';

/// Area amministratore (primo passo): elenco negozi con crediti e sospensione.
/// Le funzioni del database controllano che chi le usa sia davvero admin.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  List<Map<String, dynamic>> _negozi = [];
  final Map<String, int> _crediti = {};

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    final r = await db
        .from('negozi')
        .select('id, nome, comune, sospeso')
        .order('nome');
    for (final n in r) {
      _crediti[n['id']] =
          (await db.rpc('crediti_negozio', params: {'p_negozio': n['id']})
              as int?) ??
          0;
    }
    if (mounted) setState(() => _negozi = List<Map<String, dynamic>>.from(r));
  }

  Future<void> _azione(String funzione, Map<String, dynamic> params) async {
    try {
      await db.rpc(funzione, params: params);
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Amministrazione'),
      actions: const [EsciButton()],
    ),
    body: ListView(
      children: [
        for (final n in _negozi)
          ListTile(
            title: Text(n['nome']),
            subtitle: Text(
              '${n['comune']} · ${_crediti[n['id']]} crediti'
              '${n['sospeso'] == true ? ' · SOSPESO' : ''}',
            ),
            trailing: Wrap(
              children: [
                IconButton(
                  tooltip: 'Regala 100 crediti',
                  icon: const Icon(Icons.add_card),
                  onPressed: () => _azione('admin_crediti', {
                    'p_negozio': n['id'],
                    'p_crediti': 100,
                    'p_nota': 'Regalo amministratore',
                  }),
                ),
                IconButton(
                  tooltip: n['sospeso'] == true ? 'Riattiva' : 'Sospendi',
                  icon: Icon(
                    n['sospeso'] == true ? Icons.play_arrow : Icons.block,
                  ),
                  onPressed: () => _azione('admin_sospendi', {
                    'p_tabella': 'negozi',
                    'p_id': n['id'],
                    'p_sospeso': n['sospeso'] != true,
                  }),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
