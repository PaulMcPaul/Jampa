import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';

/// La mappa c'è solo nell'app Android: lì è gratuita. Nel browser servirebbe
/// un'altra chiave, a pagamento oltre una certa soglia di aperture.
bool get mappaDisponibile =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// La mappa sta dentro schede che scorrono: così i gesti restano a lei.
final _gestiMappa = {
  Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
};

/// Zoom con cui un cerchio di [raggioM] metri riempie quasi tutto [lato]
/// (il lato corto della mappa, in pixel logici).
double zoomPerRaggio(double raggioM, double lat, double lato) {
  final metriPerPixel = raggioM * 2 * 1.15 / math.max(lato, 1);
  final alloZoomZero = 156543.034 * math.cos(lat * math.pi / 180);
  return (math.log(alloZoomZero / metriPerPixel) / math.ln2).clamp(3, 20);
}

// ----------------------------------------------------------------- Negozi vicini
/// Mappa dei negozi trovati, con il cerchio della distanza scelta.
class MappaNegozi extends StatefulWidget {
  const MappaNegozi({
    super.key,
    required this.centro,
    required this.raggioM,
    required this.negozi,
    required this.descrizione,
    required this.onApri,
  });
  final LatLng centro;
  final double raggioM;
  final List<Map<String, dynamic>> negozi;
  final String Function(Map<String, dynamic> negozio) descrizione;
  final void Function(String negozioId) onApri;

  @override
  State<MappaNegozi> createState() => _MappaNegoziState();
}

class _MappaNegoziState extends State<MappaNegozi> {
  GoogleMapController? _mappa;
  double _lato = 300;

  CameraPosition get _inquadratura => CameraPosition(
    target: widget.centro,
    zoom: zoomPerRaggio(widget.raggioM, widget.centro.latitude, _lato),
  );

  @override
  void didUpdateWidget(MappaNegozi prima) {
    super.didUpdateWidget(prima);
    if (prima.raggioM != widget.raggioM || prima.centro != widget.centro) {
      _mappa?.animateCamera(CameraUpdate.newCameraPosition(_inquadratura));
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, spazio) {
      _lato = spazio.biggest.shortestSide;
      return GoogleMap(
        initialCameraPosition: _inquadratura,
        onMapCreated: (c) => _mappa = c,
        gestureRecognizers: _gestiMappa,
        myLocationEnabled: true,
        circles: {
          Circle(
            circleId: const CircleId('distanza'),
            center: widget.centro,
            radius: widget.raggioM,
            strokeWidth: 2,
            strokeColor: const Color(jampaBlu),
            fillColor: const Color(jampaBlu).withValues(alpha: 0.12),
          ),
        },
        markers: {
          for (final n in widget.negozi)
            Marker(
              markerId: MarkerId(n['id'] as String),
              position: LatLng(
                (n['lat'] as num).toDouble(),
                (n['lng'] as num).toDouble(),
              ),
              infoWindow: InfoWindow(
                title: n['nome'] as String,
                snippet: widget.descrizione(n),
                onTap: () => widget.onApri(n['id'] as String),
              ),
            ),
        },
      );
    },
  );
}

// ----------------------------------------------------------------- Posizione del negozio
/// Piccola mappa ferma: toccandola si apre [SpostaSegnaposto].
class AnteprimaPosizione extends StatelessWidget {
  const AnteprimaPosizione({
    super.key,
    required this.posizione,
    required this.onTocca,
  });
  final LatLng posizione;
  final VoidCallback? onTocca;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      height: 180,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AbsorbPointer(
            child: GoogleMap(
              // La mappa ferma non segue i cambi: con una chiave nuova si ricrea.
              key: ValueKey(posizione),
              liteModeEnabled: true,
              initialCameraPosition: CameraPosition(
                target: posizione,
                zoom: 16,
              ),
              markers: {
                Marker(
                  markerId: const MarkerId('negozio'),
                  position: posizione,
                ),
              },
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(onTap: onTocca),
          ),
        ],
      ),
    ),
  );
}

/// Mappa a tutto schermo per correggere la posizione del negozio.
/// Restituisce il punto scelto, o null se si torna indietro.
class SpostaSegnaposto extends StatefulWidget {
  const SpostaSegnaposto({super.key, required this.partenza});
  final LatLng partenza;

  @override
  State<SpostaSegnaposto> createState() => _SpostaSegnapostoState();
}

class _SpostaSegnapostoState extends State<SpostaSegnaposto> {
  late LatLng _punto = widget.partenza;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Posizione del negozio')),
    body: Column(
      children: [
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Tocca il punto giusto sulla mappa, oppure tieni premuto il '
            'segnaposto e trascinalo.',
          ),
        ),
        Expanded(
          child: GoogleMap(
            initialCameraPosition: CameraPosition(
              target: widget.partenza,
              zoom: 18,
            ),
            mapToolbarEnabled: false,
            onTap: (p) => setState(() => _punto = p),
            markers: {
              Marker(
                markerId: const MarkerId('negozio'),
                position: _punto,
                draggable: true,
                onDragEnd: (p) => setState(() => _punto = p),
              ),
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _punto == widget.partenza
                    ? null
                    : () => Navigator.pop(context, _punto),
                icon: const Icon(Icons.check),
                label: const Text('Usa questa posizione'),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
