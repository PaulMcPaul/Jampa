import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:jampa/schermate/mappa.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('sulla mappa del sito il segnaposto va dove si tocca', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    LatLng? scelto;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => scelto = await Navigator.of(context).push(
              MaterialPageRoute<LatLng>(
                builder: (_) =>
                    const SpostaSegnaposto(partenza: LatLng(45.6105, 8.85)),
              ),
            ),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await t.tap(find.text('apri'));
    await t.pumpAndSettle();
    await t.tapAt(
      t.getCenter(find.byKey(const Key('segnaposto'))) + const Offset(100, -80),
    );
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Usa questa posizione'));
    await t.pumpAndSettle();
    expect(scelto!.latitude, greaterThan(45.6105)); // più in alto = più a nord
    expect(scelto!.longitude, greaterThan(8.85));
    debugDefaultTargetPlatformOverride = null;
  });
}
