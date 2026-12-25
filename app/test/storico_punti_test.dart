import 'package:flutter_test/flutter_test.dart';
import 'package:jampa/schermate/utente.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _mostra(WidgetTester t, Map<String, dynamic> m) =>
    t.pumpWidget(MaterialApp(home: Scaffold(body: MovimentoPunti(m))));

void main() {
  testWidgets('acquisto: negozio, promozione e punti', (t) async {
    await _mostra(t, {
      'punti': 10,
      'motivo': 'acquisto',
      'creato_il': '2026-12-22T10:05:00',
      'notifiche': {
        'promozioni': {
          'titolo': 'Pane a metà prezzo',
          'negozi': {'nome': 'Panetteria'},
        },
      },
    });
    expect(find.text('Acquisto con il QR'), findsOneWidget);
    expect(
      find.text('Panetteria · Pane a metà prezzo\n22/12/2026, 10:05'),
      findsOneWidget,
    );
    expect(find.text('+10'), findsOneWidget);
  });

  testWidgets('correzione con motivo e senza promozione', (t) async {
    await _mostra(t, {
      'punti': -5,
      'motivo': 'punti doppi',
      'creato_il': '2026-12-22T10:05:00',
      'notifiche': null,
    });
    expect(find.text('Correzione di Jampa: punti doppi'), findsOneWidget);
    expect(find.text('22/12/2026, 10:05'), findsOneWidget);
    expect(find.text('-5'), findsOneWidget);
  });
}
