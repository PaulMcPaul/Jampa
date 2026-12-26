import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:jampa/schermate/mappa.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('sulla mappa del sito si tocca un negozio e si apre', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    String? aperto;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MappaNegozi(
            centro: const LatLng(45.61, 8.85),
            raggioM: 1000,
            negozi: const [
              {'id': 'a', 'nome': 'Panetteria', 'lat': 45.612, 'lng': 8.852},
              {'id': 'b', 'nome': 'Fioraio', 'lat': 45.608, 'lng': 8.846},
            ],
            descrizione: (n) => 'a due passi',
            onApri: (id) => aperto = id,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.text('Fioraio'), findsNothing);
    await t.tap(find.byKey(const ValueKey('negozio-b')));
    await t.pumpAndSettle();
    await t.tap(find.text('Fioraio'));
    expect(aperto, 'b');
    debugDefaultTargetPlatformOverride = null;
  });
}
