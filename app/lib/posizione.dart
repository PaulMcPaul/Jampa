import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'main.dart';

/// Tiene aggiornata la posizione dell'utente nel database.
///
/// Con l'app aperta la manda quando l'utente si sposta di almeno 100 m e
/// comunque ogni 20 minuti. Con l'app chiusa, solo su Android e solo con il
/// permesso "Consenti sempre", ci pensa PosizioneSfondo.kt (circa ogni 15
/// minuti). Al database serve una posizione di meno di 2 ore.
class Posizione {
  Posizione._();

  static StreamSubscription<Position>? _flusso;
  static Timer? _orologio;
  static Position? _ultima;
  static DateTime? _inviataIl;
  static Position? _luogoDi;
  static Map<String, String?> _luogo = {};

  static bool get attiva => _flusso != null;

  static const _android = MethodChannel('jampa/posizione');

  static bool get _suAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> _chiedi(String cosa) async =>
      _suAndroid && await _android.invokeMethod<bool>(cosa) == true;

  /// Vero se le promozioni possono arrivare anche con l'app chiusa.
  static Future<bool> permessoSempre() => _chiedi('permessoSempre');

  /// Vero se si può ancora proporre "Consenti sempre": una volta sola da soli,
  /// poi unicamente se è la persona a chiederlo dal Profilo.
  static Future<bool> daProporreSempre({bool insisti = false}) async =>
      _suAndroid &&
      !await permessoSempre() &&
      (insisti || !await _chiedi('giaChiesto'));

  /// La persona ha detto di no a "Consenti sempre": non riproporlo da soli.
  static Future<void> nonProporreSempre() async {
    if (_suAndroid) await _android.invokeMethod<void>('segnaChiesto');
  }

  /// Chiede il permesso (se serve) e comincia a seguire la posizione.
  /// Prima va mostrato l'avviso (vedi avvisoPosizione in privacy.dart).
  static Future<void> avvia({bool insisti = false}) async {
    var permesso = await Geolocator.checkPermission();
    if (permesso == LocationPermission.denied) {
      permesso = await Geolocator.requestPermission();
    }
    if (permesso == LocationPermission.denied ||
        permesso == LocationPermission.deniedForever) {
      throw 'Serve il permesso di posizione per ricevere le promozioni vicine';
    }
    if (await daProporreSempre(insisti: insisti)) {
      await _android.invokeMethod<bool>('chiediSempre');
    }
    await _avviaSfondo();
    if (attiva) return;

    // Prima posizione subito, poi gli aggiornamenti.
    try {
      await _invia(await Geolocator.getCurrentPosition(), forza: true);
    } catch (e) {
      debugPrint('Posizione iniziale non disponibile: $e');
    }
    // Uscito dall'account mentre si cercava la posizione: non seguirla.
    if (db.auth.currentUser == null || attiva) return;

    _flusso =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            distanceFilter: 100,
          ),
        ).listen(
          (p) => _invia(p),
          onError: (e) => debugPrint('Errore posizione: $e'),
        );
    _orologio = Timer.periodic(const Duration(minutes: 20), (_) {
      final p = _ultima;
      if (p != null) _invia(p, forza: true);
    });
  }

  /// Con "Consenti sempre": dà al telefono la chiave per mandare la posizione
  /// anche ad app chiusa. Se non riesce, l'app funziona comunque da aperta.
  static Future<void> _avviaSfondo() async {
    if (!await permessoSempre()) return;
    try {
      if (await _chiedi('attiva')) {
        await _android.invokeMethod<void>('riprendi');
        return;
      }
      final chiave = await db.rpc('nuova_chiave_posizione') as String;
      if (db.auth.currentUser == null) return;
      await _android.invokeMethod<void>('avvia', {
        'chiave': chiave,
        'url': supabaseUrl,
        'apiKey': supabaseKey,
        'province': jsonEncode(_province),
      });
    } catch (e) {
      debugPrint('Posizione ad app chiusa non avviata: $e');
    }
  }

  /// Smette di seguire la posizione (all'uscita o se l'utente spegne le notifiche).
  static Future<void> ferma() async {
    await _flusso?.cancel();
    _flusso = null;
    _orologio?.cancel();
    _orologio = null;
    _ultima = null;
    if (!_suAndroid) return;
    await _android.invokeMethod<void>('ferma');
    if (db.auth.currentUser == null) return;
    try {
      await db.rpc('togli_chiave_posizione');
    } catch (e) {
      debugPrint('Chiave posizione non tolta: $e');
    }
  }

  static Future<void> _invia(Position p, {bool forza = false}) async {
    _ultima = p;
    final ora = DateTime.now();
    final recente =
        _inviataIl != null &&
        ora.difference(_inviataIl!) < const Duration(minutes: 2);
    if (!forza && recente) return;
    if (db.auth.currentUser == null) return;
    _inviataIl = ora;
    try {
      final luogo = await _comuneDa(p);
      await db.rpc(
        'aggiorna_posizione',
        params: {
          'p_lat': p.latitude,
          'p_lng': p.longitude,
          'p_comune': luogo['comune'],
          'p_provincia': luogo['provincia'],
          'p_regione': luogo['regione'],
        },
      );
    } catch (e) {
      debugPrint('Invio posizione non riuscito: $e');
    }
  }

  /// Comune, provincia (sigla, es. VA) e regione dalla posizione.
  /// Si ricalcola solo se l'utente si è spostato di più di 1 km.
  static Future<Map<String, String?>> _comuneDa(Position p) async {
    if (kIsWeb) return const {}; // nel browser il servizio non c'è
    final prima = _luogoDi;
    if (prima != null &&
        _luogo.isNotEmpty &&
        Geolocator.distanceBetween(
              prima.latitude,
              prima.longitude,
              p.latitude,
              p.longitude,
            ) <
            1000) {
      return _luogo;
    }
    try {
      final luoghi = await Geocoding(locale: const Locale('it', 'IT'))
          .placemarkFromCoordinates(p.latitude, p.longitude);
      if (luoghi.isEmpty) return _luogo;
      final l = luoghi.first;
      _luogo = {
        'comune': _pulito(l.locality) ?? _pulito(l.subAdministrativeArea),
        'provincia': siglaProvincia(l.subAdministrativeArea),
        'regione': _pulito(l.administrativeArea),
      };
      _luogoDi = p;
    } catch (e) {
      debugPrint('Comune non trovato: $e');
    }
    return _luogo;
  }

  static String? _pulito(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}

/// Trasforma "Provincia di Varese", "Città Metropolitana di Milano" o "Varese"
/// nella sigla (VA, MI...), come è salvata nei negozi.
String? siglaProvincia(String? nome) {
  if (nome == null || nome.trim().isEmpty) return null;
  final t = nome.trim();
  if (RegExp(r'^[A-Z]{2}$').hasMatch(t)) return t;
  var k = _chiave(t);
  for (final via in const [
    'citta metropolitana di ',
    'citta metropolitana ',
    'libero consorzio comunale di ',
    'provincia autonoma di ',
    'provincia di ',
    'provincia del ',
    'provincia della ',
    'provincia dell\'',
    'province of ',
    'metropolitan city of ',
  ]) {
    if (k.startsWith(via)) k = k.substring(via.length);
  }
  return _province[k] ?? t;
}

String _chiave(String s) {
  const accenti = {
    'à': 'a',
    'á': 'a',
    'è': 'e',
    'é': 'e',
    'ì': 'i',
    'í': 'i',
    'ò': 'o',
    'ó': 'o',
    'ù': 'u',
    'ú': 'u',
    '’': '\'',
  };
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    b.write(accenti[c] ?? c);
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

const _province = {
  'agrigento': 'AG',
  'alessandria': 'AL',
  'ancona': 'AN',
  'aosta': 'AO',
  'valle d\'aosta': 'AO',
  'arezzo': 'AR',
  'ascoli piceno': 'AP',
  'asti': 'AT',
  'avellino': 'AV',
  'bari': 'BA',
  'barletta-andria-trani': 'BT',
  'barletta andria trani': 'BT',
  'belluno': 'BL',
  'benevento': 'BN',
  'bergamo': 'BG',
  'biella': 'BI',
  'bologna': 'BO',
  'bolzano': 'BZ',
  'alto adige': 'BZ',
  'bozen': 'BZ',
  'brescia': 'BS',
  'brindisi': 'BR',
  'cagliari': 'CA',
  'caltanissetta': 'CL',
  'campobasso': 'CB',
  'caserta': 'CE',
  'catania': 'CT',
  'catanzaro': 'CZ',
  'chieti': 'CH',
  'como': 'CO',
  'cosenza': 'CS',
  'cremona': 'CR',
  'crotone': 'KR',
  'cuneo': 'CN',
  'enna': 'EN',
  'fermo': 'FM',
  'ferrara': 'FE',
  'firenze': 'FI',
  'florence': 'FI',
  'foggia': 'FG',
  'forli-cesena': 'FC',
  'forli cesena': 'FC',
  'frosinone': 'FR',
  'genova': 'GE',
  'genoa': 'GE',
  'gorizia': 'GO',
  'grosseto': 'GR',
  'imperia': 'IM',
  'isernia': 'IS',
  'l\'aquila': 'AQ',
  'la spezia': 'SP',
  'latina': 'LT',
  'lecce': 'LE',
  'lecco': 'LC',
  'livorno': 'LI',
  'lodi': 'LO',
  'lucca': 'LU',
  'macerata': 'MC',
  'mantova': 'MN',
  'mantua': 'MN',
  'massa-carrara': 'MS',
  'massa e carrara': 'MS',
  'massa carrara': 'MS',
  'matera': 'MT',
  'messina': 'ME',
  'milano': 'MI',
  'milan': 'MI',
  'modena': 'MO',
  'monza e brianza': 'MB',
  'monza e della brianza': 'MB',
  'napoli': 'NA',
  'naples': 'NA',
  'novara': 'NO',
  'nuoro': 'NU',
  'ogliastra': 'OG',
  'oristano': 'OR',
  'padova': 'PD',
  'padua': 'PD',
  'palermo': 'PA',
  'parma': 'PR',
  'pavia': 'PV',
  'perugia': 'PG',
  'pesaro e urbino': 'PU',
  'pesaro urbino': 'PU',
  'pescara': 'PE',
  'piacenza': 'PC',
  'pisa': 'PI',
  'pistoia': 'PT',
  'pordenone': 'PN',
  'potenza': 'PZ',
  'prato': 'PO',
  'ragusa': 'RG',
  'ravenna': 'RA',
  'reggio calabria': 'RC',
  'reggio di calabria': 'RC',
  'reggio emilia': 'RE',
  'reggio nell\'emilia': 'RE',
  'rieti': 'RI',
  'rimini': 'RN',
  'roma': 'RM',
  'rome': 'RM',
  'rovigo': 'RO',
  'salerno': 'SA',
  'sassari': 'SS',
  'savona': 'SV',
  'siena': 'SI',
  'siracusa': 'SR',
  'sondrio': 'SO',
  'sud sardegna': 'SU',
  'medio campidano': 'VS',
  'sulcis iglesiente': 'SU',
  'taranto': 'TA',
  'teramo': 'TE',
  'terni': 'TR',
  'torino': 'TO',
  'turin': 'TO',
  'trapani': 'TP',
  'trento': 'TN',
  'trentino': 'TN',
  'treviso': 'TV',
  'trieste': 'TS',
  'udine': 'UD',
  'varese': 'VA',
  'venezia': 'VE',
  'venice': 'VE',
  'verbano-cusio-ossola': 'VB',
  'verbano cusio ossola': 'VB',
  'vercelli': 'VC',
  'verona': 'VR',
  'vibo valentia': 'VV',
  'vicenza': 'VI',
  'viterbo': 'VT',
};

String? _pieno(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();

/// Comune, provincia (sigla) e regione di un punto. Vuoto se non si trovano.
Future<Map<String, String?>> luogoDaCoordinate(double lat, double lng) async {
  try {
    if (kIsWeb) {
      final r = await _osm('reverse', {'lat': '$lat', 'lon': '$lng'});
      return r is Map ? luogoDaOsm(r['address']) : const {};
    }
    final luoghi = await Geocoding(locale: const Locale('it', 'IT'))
        .placemarkFromCoordinates(lat, lng);
    if (luoghi.isEmpty) return const {};
    final l = luoghi.first;
    return {
      'comune': _pieno(l.locality) ?? _pieno(l.subAdministrativeArea),
      'provincia': siglaProvincia(l.subAdministrativeArea),
      'regione': _pieno(l.administrativeArea),
    };
  } catch (e) {
    debugPrint('Luogo non trovato: $e');
    return const {};
  }
}

/// Posizione di un indirizzo (es. "Via Milano 10, Busto Arsizio"), con comune,
/// provincia e regione. Null se non si trova o se il servizio non risponde.
Future<({double lat, double lng, Map<String, String?> luogo})?> cercaIndirizzo(
  String indirizzo,
) async {
  try {
    if (kIsWeb) {
      final r = await _osm('search', {
        'q': indirizzo,
        'countrycodes': 'it',
        'limit': '1',
      });
      if (r is! List || r.isEmpty) return null;
      final primo = r.first as Map;
      return (
        lat: double.parse(primo['lat'] as String),
        lng: double.parse(primo['lon'] as String),
        luogo: luogoDaOsm(primo['address']),
      );
    }
    final r = await Geocoding(locale: const Locale('it', 'IT'))
        .locationFromAddress('$indirizzo, Italia');
    if (r.isEmpty) return null;
    final (lat, lng) = (r.first.latitude, r.first.longitude);
    return (lat: lat, lng: lng, luogo: await luogoDaCoordinate(lat, lng));
  } catch (e) {
    debugPrint('Indirizzo non trovato: $e');
    return null;
  }
}

// Nel browser il servizio del telefono non c'è: si usa Nominatim di
// OpenStreetMap, gratuito. Le sue regole (operations.osmfoundation.org/
// policies/nominatim) chiedono: al massimo 1 richiesta al secondo in tutto il
// sito, solo su richiesta di una persona (niente suggerimenti mentre si scrive
// né richieste periodiche), risposte ripetute tenute in memoria.
final _osmFatte = <Uri, Object?>{};
Future<void> _osmTurno = Future.value();

Future<Object?> _osm(String servizio, Map<String, String> parametri) async {
  final uri = Uri.parse('$nominatimUrl/$servizio').replace(
    queryParameters: {
      ...parametri,
      'format': 'jsonv2',
      'addressdetails': '1',
      'accept-language': 'it',
    },
  );
  if (_osmFatte.containsKey(uri)) return _osmFatte[uri];
  final prima = _osmTurno;
  final fine = Completer<void>();
  _osmTurno = fine.future;
  await prima;
  try {
    final r = await http.get(uri).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) throw 'Nominatim risponde ${r.statusCode}';
    return _osmFatte[uri] = jsonDecode(utf8.decode(r.bodyBytes));
  } finally {
    Timer(const Duration(milliseconds: 1100), fine.complete);
  }
}

/// Comune, provincia (sigla) e regione da un indirizzo di OpenStreetMap.
@visibleForTesting
Map<String, String?> luogoDaOsm(Object? indirizzo) {
  if (indirizzo is! Map) return const {};
  String? campo(String nome) => _pieno(indirizzo[nome] as String?);
  final iso = campo('ISO3166-2-lvl6'); // es. IT-VA
  return {
    'comune':
        campo('city') ??
        campo('town') ??
        campo('village') ??
        campo('municipality'),
    'provincia': iso != null && RegExp(r'^IT-[A-Z]{2}$').hasMatch(iso)
        ? iso.substring(3)
        : siglaProvincia(campo('county')),
    // Per la Lombardia OpenStreetMap usa "region" al posto di "state".
    'regione': campo('state') ?? campo('region'),
  };
}
