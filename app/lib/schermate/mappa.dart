import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_map/flutter_map.dart' as osm;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:material_ui/material_ui.dart';

import '../config.dart';

/// Google Maps c'è solo nell'app Android: lì è gratuita. Nel browser servirebbe
/// un'altra chiave, a pagamento oltre una certa soglia di aperture: il sito usa
/// OpenStreetMap ([_NegoziWeb] e [_MappaWeb]).
bool get mappaDisponibile =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Segnaposto Jampa, diverso da quelli di Google: la punta in basso al centro
/// indica il punto esatto. Si ridisegna da assets/segnaposto-jampa.svg.
const _segnaposto = 'assets/segnaposto-jampa.png';
const _segnapostoLargo = 52.0;
const _segnapostoAlto = 64.0;
final _segnapostoGoogle = AssetMapBitmap(
  _segnaposto,
  width: _segnapostoLargo,
  height: _segnapostoAlto,
);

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
      if (!mappaDisponibile) {
        return _NegoziWeb(
          centro: widget.centro,
          raggioM: widget.raggioM,
          zoom: _inquadratura.zoom,
          negozi: widget.negozi,
          descrizione: widget.descrizione,
          onApri: widget.onApri,
        );
      }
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
              icon: _segnapostoGoogle,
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

/// Mappa OpenStreetMap dei negozi trovati, per il sito. Toccando un segnaposto
/// compare in basso la scheda del negozio.
class _NegoziWeb extends StatefulWidget {
  const _NegoziWeb({
    required this.centro,
    required this.raggioM,
    required this.zoom,
    required this.negozi,
    required this.descrizione,
    required this.onApri,
  });
  final LatLng centro;
  final double raggioM;
  final double zoom;
  final List<Map<String, dynamic>> negozi;
  final String Function(Map<String, dynamic> negozio) descrizione;
  final void Function(String negozioId) onApri;

  @override
  State<_NegoziWeb> createState() => _NegoziWebState();
}

class _NegoziWebState extends State<_NegoziWeb> {
  final _mappa = osm.MapController();
  String? _scelto;

  static ll.LatLng _ll(LatLng p) => ll.LatLng(p.latitude, p.longitude);

  @override
  void didUpdateWidget(_NegoziWeb prima) {
    super.didUpdateWidget(prima);
    if (prima.raggioM != widget.raggioM || prima.centro != widget.centro) {
      _mappa.move(_ll(widget.centro), widget.zoom);
    }
  }

  @override
  void dispose() {
    _mappa.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scelto = widget.negozi.where((n) => n['id'] == _scelto).firstOrNull;
    return Stack(
      children: [
        osm.FlutterMap(
          mapController: _mappa,
          options: osm.MapOptions(
            initialCenter: _ll(widget.centro),
            initialZoom: widget.zoom,
            minZoom: 3,
            maxZoom: 19,
            interactionOptions: const osm.InteractionOptions(
              flags: osm.InteractiveFlag.all & ~osm.InteractiveFlag.rotate,
            ),
            onTap: (_, _) => setState(() => _scelto = null),
          ),
          children: [
            _tasselli,
            osm.CircleLayer(
              circles: [
                osm.CircleMarker(
                  point: _ll(widget.centro),
                  radius: widget.raggioM,
                  useRadiusInMeter: true,
                  borderStrokeWidth: 2,
                  borderColor: const Color(jampaBlu),
                  color: const Color(jampaBlu).withValues(alpha: 0.12),
                ),
                // Il puntino della propria posizione.
                osm.CircleMarker(
                  point: _ll(widget.centro),
                  radius: 7,
                  borderStrokeWidth: 3,
                  borderColor: Colors.white,
                  color: const Color(0xFF1A73E8),
                ),
              ],
            ),
            osm.MarkerLayer(
              markers: [
                for (final n in widget.negozi)
                  osm.Marker(
                    point: ll.LatLng(
                      (n['lat'] as num).toDouble(),
                      (n['lng'] as num).toDouble(),
                    ),
                    width: _segnapostoLargo,
                    height: _segnapostoAlto,
                    alignment: Alignment.topCenter,
                    child: Semantics(
                      button: true,
                      label: n['nome'] as String,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          key: ValueKey('negozio-${n['id']}'),
                          onTap: () =>
                              setState(() => _scelto = n['id'] as String),
                          child: Image.asset(
                            _segnaposto,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            _attribuzione,
          ],
        ),
        if (scelto != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 28, // sopra la scritta di OpenStreetMap
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                title: Text(
                  scelto['nome'] as String,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(widget.descrizione(scelto)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.onApri(scelto['id'] as String),
              ),
            ),
          ),
      ],
    );
  }
}

final _tasselli = osm.TileLayer(
  urlTemplate: mappaWebUrl,
  userAgentPackageName: 'it.jampa.jampa',
  maxNativeZoom: 19,
);

/// OpenStreetMap chiede che questa scritta si veda sempre.
const _attribuzione = Align(
  alignment: Alignment.bottomRight,
  child: ColoredBox(
    color: Colors.white70,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Text(
        '© OpenStreetMap contributors',
        style: TextStyle(fontSize: 11, color: Colors.black87),
      ),
    ),
  ),
);

// ----------------------------------------------------------------- Posizione del negozio
/// Mappa OpenStreetMap con un segnaposto, per il sito.
class _MappaWeb extends StatelessWidget {
  const _MappaWeb({
    super.key,
    required this.centro,
    required this.punto,
    required this.zoom,
    this.onTocca,
  });
  final LatLng centro;
  final LatLng punto;
  final double zoom;

  /// Null = mappa ferma.
  final void Function(LatLng punto)? onTocca;

  @override
  Widget build(BuildContext context) => osm.FlutterMap(
    options: osm.MapOptions(
      initialCenter: ll.LatLng(centro.latitude, centro.longitude),
      initialZoom: zoom,
      maxZoom: 19,
      interactionOptions: osm.InteractionOptions(
        flags: onTocca == null
            ? osm.InteractiveFlag.none
            : osm.InteractiveFlag.all & ~osm.InteractiveFlag.rotate,
      ),
      onTap: (_, p) => onTocca?.call(LatLng(p.latitude, p.longitude)),
    ),
    children: [
      _tasselli,
      osm.MarkerLayer(
        markers: [
          osm.Marker(
            point: ll.LatLng(punto.latitude, punto.longitude),
            width: _segnapostoLargo,
            height: _segnapostoAlto,
            alignment: Alignment.topCenter,
            child: Image.asset(
              _segnaposto,
              key: const Key('segnaposto'),
              filterQuality: FilterQuality.medium,
            ),
          ),
        ],
      ),
      _attribuzione,
    ],
  );
}

/// Piccola mappa ferma: toccandola si apre [SpostaSegnaposto].
class AnteprimaPosizione extends StatelessWidget {
  const AnteprimaPosizione({
    super.key,
    required this.posizione,
    required this.onTocca,
    this.zoom = 16,
  });
  final LatLng posizione;
  final double zoom;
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
            // La mappa ferma non segue i cambi: con una chiave nuova si ricrea.
            child: mappaDisponibile
                ? GoogleMap(
                    key: ValueKey(posizione),
                    liteModeEnabled: true,
                    initialCameraPosition: CameraPosition(
                      target: posizione,
                      zoom: zoom,
                    ),
                    markers: {
                      Marker(
                        markerId: const MarkerId('negozio'),
                        icon: _segnapostoGoogle,
                        position: posizione,
                      ),
                    },
                  )
                : _MappaWeb(
                    key: ValueKey(posizione),
                    centro: posizione,
                    punto: posizione,
                    zoom: zoom,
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
  const SpostaSegnaposto({super.key, required this.partenza, this.zoom = 18});
  final LatLng partenza;
  final double zoom;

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
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            mappaDisponibile
                ? 'Tocca il punto giusto sulla mappa, oppure tieni premuto il '
                      'segnaposto e trascinalo.'
                : 'Tocca il punto giusto sulla mappa: il segnaposto si sposta '
                      'lì. Trascina la mappa per muoverti.',
          ),
        ),
        Expanded(
          child: mappaDisponibile
              ? GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: widget.partenza,
                    zoom: widget.zoom,
                  ),
                  mapToolbarEnabled: false,
                  onTap: (p) => setState(() => _punto = p),
                  markers: {
                    Marker(
                      markerId: const MarkerId('negozio'),
                      icon: _segnapostoGoogle,
                      position: _punto,
                      draggable: true,
                      onDragEnd: (p) => setState(() => _punto = p),
                    ),
                  },
                )
              : _MappaWeb(
                  centro: widget.partenza,
                  punto: _punto,
                  zoom: widget.zoom,
                  onTocca: (p) => setState(() => _punto = p),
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
