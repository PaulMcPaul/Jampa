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

  testWidgets('anche sul telefono la foto si vede intera', (t) async {
    expect(await adattamento(t, 400), BoxFit.contain);
  });

  testWidgets('anche le miniature sono intere', (t) async {
    expect(await adattamento(t, 400, larghezza: 56), BoxFit.contain);
  });
}
