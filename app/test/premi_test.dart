import 'package:flutter_test/flutter_test.dart';
import 'package:jampa/schermate/utente.dart';
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> _mostra(WidgetTester t, Map<String, dynamic> p) =>
    t.pumpWidget(MaterialApp(home: Scaffold(body: RigaPremio(p))));

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: 'http://localhost', publishableKey: 'prova');
  });

  testWidgets('premio con foto: intera, con nome, punti e lucchetto', (
    t,
  ) async {
    await _mostra(t, {'nome': 'Maglietta', 'punti': 600, 'foto': 'a/b.jpg'});
    expect(t.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
    expect(find.text('Maglietta'), findsOneWidget);
    expect(find.text('600 punti'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });

  testWidgets('premio senza foto (o colonna non ancora creata)', (t) async {
    await _mostra(t, {'nome': 'Felpa', 'punti': 1000});
    expect(find.byType(Image), findsNothing);
    expect(find.text('Felpa'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });
}
