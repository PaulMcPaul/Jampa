import 'package:flutter_test/flutter_test.dart';
import 'package:jampa/schermate/negozio.dart';
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: 'http://localhost', publishableKey: 'prova');
  });

  Future<BoxFit?> adattamento(
    WidgetTester t,
    double larghezzaSchermo, {
    double? larghezza,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(larghezzaSchermo, 800);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(home: fotoOVuoto('a/b.jpg', larghezza: larghezza)),
    );
    return t.widget<Image>(find.byType(Image)).fit;
  }

  testWidgets('sul computer la foto si vede intera', (t) async {
    expect(await adattamento(t, 1900), BoxFit.contain);
  });

  testWidgets('sul telefono la foto riempie il riquadro', (t) async {
    expect(await adattamento(t, 400), BoxFit.cover);
  });

  testWidgets('le miniature restano piene anche sul computer', (t) async {
    expect(await adattamento(t, 1900, larghezza: 56), BoxFit.cover);
  });
}
