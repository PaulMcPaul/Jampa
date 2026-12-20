import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../main.dart';

/// Carica una foto nella cartella dell'account e restituisce il percorso.
/// Il tipo (jpg/png/webp) viene indicato sempre, altrimenti Supabase la rifiuta.
Future<String> caricaFoto(XFile f) async {
  var tipo = f.mimeType ?? '';
  final nome = f.name.toLowerCase();
  if (!tipo.startsWith('image/')) {
    tipo = nome.endsWith('.png')
        ? 'image/png'
        : nome.endsWith('.webp')
        ? 'image/webp'
        : 'image/jpeg';
  }
  if (!const ['image/jpeg', 'image/png', 'image/webp'].contains(tipo)) {
    throw 'Formato non supportato: usa foto JPG, PNG o WEBP';
  }
  final estensione = {'image/png': 'png', 'image/webp': 'webp'}[tipo] ?? 'jpg';
  final percorso =
      '${db.auth.currentUser!.id}/${DateTime.now().microsecondsSinceEpoch}.$estensione';
  await db.storage
      .from('foto')
      .uploadBinary(
        percorso,
        await f.readAsBytes(),
        fileOptions: FileOptions(contentType: tipo),
      );
  return percorso;
}

String urlFoto(String percorso) =>
    db.storage.from('foto').getPublicUrl(percorso);

/// Sceglie una o più foto dal telefono (ridimensionate, senza tagli).
Future<List<XFile>> scegliFoto() =>
    ImagePicker().pickMultiImage(maxWidth: 1600, imageQuality: 85);

/// Galleria modificabile: foto del profilo (tabella foto_profili, colonna profilo_id)
/// o del negozio (tabella foto_negozi, colonna negozio_id).
class GalleriaFoto extends StatefulWidget {
  const GalleriaFoto({
    super.key,
    required this.tabella,
    required this.colonna,
    required this.id,
    required this.titolo,
  });
  final String tabella;
  final String colonna;
  final String id;
  final String titolo;

  @override
  State<GalleriaFoto> createState() => _GalleriaFotoState();
}

class _GalleriaFotoState extends State<GalleriaFoto> {
  List<Map<String, dynamic>> _foto = [];
  bool _caricamento = false;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final r = await db
          .from(widget.tabella)
          .select('id, percorso, ordine')
          .eq(widget.colonna, widget.id)
          .order('ordine');
      if (mounted) setState(() => _foto = List<Map<String, dynamic>>.from(r));
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  Future<void> _aggiungi() async {
    final scelte = await scegliFoto();
    if (scelte.isEmpty) return;
    setState(() => _caricamento = true);
    try {
      var ordine = _foto.length;
      for (final f in scelte) {
        final percorso = await caricaFoto(f);
        await db.from(widget.tabella).insert({
          widget.colonna: widget.id,
          'percorso': percorso,
          'ordine': ordine++,
        });
      }
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    } finally {
      if (mounted) setState(() => _caricamento = false);
    }
  }

  Future<void> _elimina(Map<String, dynamic> f) async {
    try {
      await db.from(widget.tabella).delete().eq('id', f['id']);
      await db.storage.from('foto').remove([f['percorso']]);
      await _carica();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              widget.titolo,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          if (_caricamento)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(),
            )
          else
            TextButton.icon(
              onPressed: _aggiungi,
              icon: const Icon(Icons.add_a_photo),
              label: const Text('Aggiungi'),
            ),
        ],
      ),
      SizedBox(
        height: 140,
        child: _foto.isEmpty
            ? const Center(child: Text('Nessuna foto'))
            : ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final f in _foto)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Stack(
                        children: [
                          Container(
                            width: 140,
                            height: 140,
                            color: Colors.black12,
                            child: Image.network(
                              urlFoto(f['percorso']),
                              fit: BoxFit.contain,
                            ),
                          ),
                          Positioned(
                            right: 0,
                            top: 0,
                            child: IconButton(
                              tooltip: 'Elimina',
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () => _elimina(f),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    ],
  );
}
