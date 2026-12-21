import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'main.dart';

/// Tiene aggiornata la posizione dell'utente nel database, anche quando
/// l'app è in secondo piano (su Android resta una piccola notifica fissa
/// "Jampa cerca promozioni vicino a te", come vuole il sistema).
///
/// Manda la posizione quando l'utente si sposta di almeno 100 m e comunque
/// ogni 20 minuti, così il database sa che l'app è attiva (serve meno di 2 ore).
class Posizione {
  Posizione._();

  static StreamSubscription<Position>? _flusso;
  static Timer? _orologio;
  static Position? _ultima;
  static DateTime? _inviataIl;
  static Position? _luogoDi;
  static Map<String, String?> _luogo = {};

  static bool get attiva => _flusso != null;

  /// Chiede il permesso (se serve) e comincia a seguire la posizione.
  static Future<void> avvia() async {
    if (attiva) return;
    var permesso = await Geolocator.checkPermission();
    if (permesso == LocationPermission.denied) {
      permesso = await Geolocator.requestPermission();
    }
    if (permesso == LocationPermission.denied ||
        permesso == LocationPermission.deniedForever) {
      throw 'Serve il permesso di posizione per ricevere le promozioni vicine';
    }

    // Prima posizione subito, poi gli aggiornamenti.
    try {
      await _invia(await Geolocator.getCurrentPosition(), forza: true);
    } catch (e) {
      debugPrint('Posizione iniziale non disponibile: $e');
    }

    _flusso = Geolocator.getPositionStream(locationSettings: _impostazioni())
        .listen(
          (p) => _invia(p),
          onError: (e) => debugPrint('Errore posizione: $e'),
        );
    _orologio = Timer.periodic(const Duration(minutes: 20), (_) {
      final p = _ultima;
      if (p != null) _invia(p, forza: true);
    });
  }

  /// Smette di seguire la posizione (all'uscita o se l'utente spegne le notifiche).
  static Future<void> ferma() async {
    await _flusso?.cancel();
    _flusso = null;
    _orologio?.cancel();
    _orologio = null;
  }

  static LocationSettings _impostazioni() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: 100,
        intervalDuration: const Duration(minutes: 2),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Jampa è attiva',
          notificationText: 'Cerca le promozioni dei negozi vicino a te',
          notificationChannelName: 'Posizione in secondo piano',
          notificationIcon: AndroidResource(
            name: 'ic_stat_jampa',
            defType: 'drawable',
          ),
          color: Color(jampaBlu),
          setOngoing: true,
        ),
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.medium,
      distanceFilter: 100,
    );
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

/// Comune, provincia (sigla) e regione di un punto. Vuoto nel browser.
Future<Map<String, String?>> luogoDaCoordinate(double lat, double lng) async {
  if (kIsWeb) return const {};
  try {
    final luoghi = await Geocoding(locale: const Locale('it', 'IT'))
        .placemarkFromCoordinates(lat, lng);
    if (luoghi.isEmpty) return const {};
    final l = luoghi.first;
    String? pulito(String? s) =>
        (s == null || s.trim().isEmpty) ? null : s.trim();
    return {
      'comune': pulito(l.locality) ?? pulito(l.subAdministrativeArea),
      'provincia': siglaProvincia(l.subAdministrativeArea),
      'regione': pulito(l.administrativeArea),
    };
  } catch (_) {
    return const {};
  }
}

/// Coordinate di un indirizzo (es. "Via Milano 10, Busto Arsizio").
/// Nel browser non c'è il servizio: restituisce null.
Future<({double lat, double lng})?> coordinateDaIndirizzo(
  String indirizzo,
) async {
  if (kIsWeb) return null;
  try {
    final r = await Geocoding(locale: const Locale('it', 'IT'))
        .locationFromAddress(indirizzo);
    if (r.isEmpty) return null;
    return (lat: r.first.latitude, lng: r.first.longitude);
  } catch (_) {
    return null;
  }
}
