import 'package:flutter_test/flutter_test.dart';
import 'package:jampa/posizione.dart';

void main() {
  test('comune, sigla e regione da OpenStreetMap', () {
    expect(
      luogoDaOsm({
        'road': 'Via Milano',
        'town': 'Busto Arsizio',
        'county': 'Varese',
        'ISO3166-2-lvl6': 'IT-VA',
        'state': 'Lombardia',
      }),
      {'comune': 'Busto Arsizio', 'provincia': 'VA', 'regione': 'Lombardia'},
    );
  });

  test('senza codice ISO la sigla viene dal nome della provincia', () {
    expect(
      luogoDaOsm({'city': 'Milano', 'county': 'Città Metropolitana di Milano'}),
      {'comune': 'Milano', 'provincia': 'MI', 'regione': null},
    );
  });

  test('risposta senza indirizzo', () => expect(luogoDaOsm(null), isEmpty));
}
