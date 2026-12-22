import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../posizione.dart';
import 'mappa.dart';
import 'negozio.dart';

/// Centro di Busto Arsizio: da qui si parte se non si trova nemmeno il comune.
const _centroPredefinito = LatLng(45.6120, 8.8518);

/// Scelta della posizione del negozio, uguale per "Apri il tuo negozio" e per
/// i dati del negozio: dall'indirizzo scritto, spostando il segnaposto sulla
/// mappa oppure, solo se si vuole, con il GPS.
mixin PosizioneNegozio<T extends StatefulWidget> on State<T> {
  TextEditingController get indirizzo;
  TextEditingController get comune;

  /// Vero se il negozio esiste già, e quindi ha già una posizione.
  bool get giaAperto;

  LatLng? punto;
  bool occupato = false;
  bool posizioneCambiata = false;

  /// La via non si è trovata: il segnaposto è solo al centro del comune.
  bool approssimata = false;

  Map<String, String?> _luogo = {};

  /// Indirizzo a cui si riferisce [punto] (null = preso con il GPS).
  String? _indirizzoDelPunto;

  String get _indirizzoScritto => [
    indirizzo.text.trim(),
    comune.text.trim(),
  ].where((x) => x.isNotEmpty).join(', ');

  /// Vero se manca la posizione o se l'indirizzo è cambiato dopo averla scelta.
  bool get posizioneDaCercare =>
      punto == null ||
      (_indirizzoDelPunto != null && _indirizzoDelPunto != _indirizzoScritto);

  /// Colonne della tabella negozi da salvare.
  Map<String, Object?> get datiPosizione => {
    'lat': punto!.latitude,
    'lng': punto!.longitude,
    if ((_luogo['provincia'] ?? '') != '') 'provincia': _luogo['provincia'],
    if ((_luogo['regione'] ?? '') != '') 'regione': _luogo['regione'],
  };

  void _imposta(
    LatLng p,
    Map<String, String?> luogo, {
    bool centroComune = false,
    bool gps = false,
  }) => setState(() {
    punto = p;
    _luogo = luogo;
    approssimata = centroComune;
    posizioneCambiata = true;
    if ((luogo['comune'] ?? '') != '') comune.text = luogo['comune']!;
    _indirizzoDelPunto = gps ? null : _indirizzoScritto;
  });

  /// Cerca l'indirizzo scritto. Se non si trova mette il segnaposto al centro
  /// del comune, da spostare a mano: così si va avanti in ogni caso.
  Future<void> cercaDaIndirizzo({required String poi}) async {
    if (indirizzo.text.trim().isEmpty) {
      avviso(context, 'Scrivi prima l\'indirizzo');
      return;
    }
    setState(() => occupato = true);
    try {
      final trovato = await cercaIndirizzo(_indirizzoScritto);
      if (!mounted) return;
      if (trovato != null) {
        _imposta(LatLng(trovato.lat, trovato.lng), trovato.luogo);
        avviso(context, 'Posizione trovata. $poi');
        return;
      }
      // C'è già una posizione buona: meglio quella del centro del comune.
      if (giaAperto ||
          (punto != null && !approssimata && !posizioneDaCercare)) {
        avviso(
          context,
          'Indirizzo non trovato: controllalo, oppure sposta il segnaposto',
        );
        return;
      }
      final nome = comune.text.trim();
      final centro = nome.isEmpty ? null : await cercaIndirizzo(nome);
      if (!mounted) return;
      _imposta(
        centro == null ? _centroPredefinito : LatLng(centro.lat, centro.lng),
        centro?.luogo ?? const {},
        centroComune: true,
      );
      avviso(
        context,
        'Indirizzo non trovato: tocca la mappa e metti il segnaposto sul '
        'negozio',
      );
    } finally {
      if (mounted) setState(() => occupato = false);
    }
  }

  Future<void> _daMappa() async {
    final prima = punto!;
    // Il messaggio in basso coprirebbe il tasto di conferma della mappa.
    ScaffoldMessenger.of(context).clearSnackBars();
    final p = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) =>
            SpostaSegnaposto(partenza: prima, zoom: approssimata ? 14 : 18),
      ),
    );
    if (p == null || !mounted) return;
    setState(() => occupato = true);
    final luogo = await luogoDaCoordinate(p.latitude, p.longitude);
    if (!mounted) return;
    _imposta(p, luogo);
    setState(() => occupato = false);
    avviso(context, 'Posizione spostata: ricordati di confermare in fondo');
  }

  Future<void> _daGps() async {
    setState(() => occupato = true);
    try {
      final p = await posizioneAttuale();
      final luogo = await luogoDaCoordinate(p.latitude, p.longitude);
      if (!mounted) return;
      _imposta(LatLng(p.latitude, p.longitude), luogo, gps: true);
    } catch (_) {
      if (mounted) {
        avviso(
          context,
          'GPS non disponibile: scrivi l\'indirizzo e premi «Trova '
          'dall\'indirizzo»',
        );
      }
    } finally {
      if (mounted) setState(() => occupato = false);
    }
  }

  List<Widget> sezionePosizione() {
    final p = punto;
    return [
      Text(
        'Posizione sulla mappa'
        '${posizioneCambiata && !approssimata ? ' (nuova, da salvare)' : ''}',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      Text(
        p == null
            ? 'La troviamo dall\'indirizzo che hai scritto. Se sei in negozio '
                  'puoi usare il GPS, ma non è obbligatorio.'
            : approssimata
            ? 'Indirizzo non trovato: tocca la mappa e metti il segnaposto sul '
                  'negozio.'
            : 'Controlla che il segnaposto sia sul negozio. Se non lo è, tocca '
                  'la mappa per spostarlo.',
        style: TextStyle(
          color: approssimata ? Colors.red.shade800 : Colors.black54,
        ),
      ),
      if (p != null) ...[
        const SizedBox(height: 8),
        AnteprimaPosizione(
          posizione: p,
          zoom: approssimata ? 13 : 16,
          onTocca: occupato ? null : _daMappa,
        ),
      ],
      Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            onPressed: occupato
                ? null
                : () => cercaDaIndirizzo(poi: 'Controllala sulla mappa'),
            icon: const Icon(Icons.search),
            label: const Text('Trova dall\'indirizzo'),
          ),
          if (p != null) ...[
            TextButton.icon(
              onPressed: occupato ? null : _daMappa,
              icon: const Icon(Icons.edit_location_alt),
              label: const Text('Sposta il segnaposto'),
            ),
            TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(
                  'https://www.google.com/maps/search/?api=1'
                  '&query=${p.latitude},${p.longitude}',
                ),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.map),
              label: const Text('Controlla su Google Maps'),
            ),
          ],
          TextButton.icon(
            onPressed: occupato ? null : _daGps,
            icon: const Icon(Icons.my_location),
            label: const Text('Usa il GPS (sono in negozio)'),
          ),
        ],
      ),
    ];
  }
}
