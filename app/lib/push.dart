import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'schermate/accesso.dart';

/// Notifiche push (Firebase Cloud Messaging), solo nell'app Android.
///
/// Se il file android/app/google-services.json non c'era quando è stato
/// costruito l'APK, Firebase non parte: l'app funziona lo stesso, solo senza push.
class Push {
  Push._();

  static bool _pronto = false;
  static bool _ascolto = false;
  static bool _admin = false;

  /// Cresce di 1 a ogni notifica arrivata: promozioni e segnalazioni si
  /// ricaricano.
  static final arrivate = ValueNotifier<int>(0);

  /// Toccata una notifica di segnalazione: l'area amministratore si apre lì.
  static bool apriSegnalazioni = false;

  /// Da chiamare una volta all'avvio dell'app.
  static Future<void> inizializza() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp();
      _pronto = true;
      FirebaseMessaging.onMessageOpenedApp.listen(_toccata);
      // App chiusa, aperta toccando la notifica: si aspetta la homepage.
      final m = await FirebaseMessaging.instance.getInitialMessage();
      if (m != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _toccata(m));
      }
    } catch (e) {
      debugPrint('Firebase non configurato, niente push: $e');
    }
  }

  static void _toccata(RemoteMessage m) {
    arrivate.value++;
    final pagine = navigatore.currentState;
    if (m.data['tipo'] != 'segnalazione' || pagine == null) return;
    apriSegnalazioni = true;
    pagine.popUntil((r) => r.isFirst);
    pagine.push(
      MaterialPageRoute(builder: (_) => const AccessoPage(ruolo: 'admin')),
    );
  }

  /// Chiede il permesso di mostrare notifiche e salva il token del telefono
  /// nelle preferenze dell'utente, così il server sa dove mandare le promozioni.
  /// Con [admin] il telefono riceve invece le segnalazioni.
  static Future<void> registra({bool admin = false}) async {
    _admin = admin;
    if (!_pronto || db.auth.currentUser == null) return;
    final fm = FirebaseMessaging.instance;
    final permesso = await fm.requestPermission();
    if (permesso.authorizationStatus == AuthorizationStatus.denied) return;
    // getToken/onTokenRefresh: le nuove register()/onRegistered richiedono
    // un'impostazione in più su Firebase; queste funzionano ovunque.
    // ignore: deprecated_member_use
    await _salva(await fm.getToken());

    if (_ascolto) return;
    _ascolto = true;
    // ignore: deprecated_member_use
    fm.onTokenRefresh.listen(_salva);
    // App aperta: la notifica di sistema non compare, mostriamo un avviso.
    FirebaseMessaging.onMessage.listen((m) {
      arrivate.value++;
      final n = m.notification;
      if (n == null) return;
      avvisoGlobale(
        [
          n.title,
          n.body,
        ].whereType<String>().where((s) => s.isNotEmpty).join(': '),
      );
    });
  }

  /// All'uscita: il telefono non deve più ricevere le promozioni di questo account.
  static Future<void> cancella() async {
    final admin = _admin;
    _admin = false;
    if (!_pronto || db.auth.currentUser == null) return;
    try {
      if (admin) {
        // ignore: deprecated_member_use
        final token = await FirebaseMessaging.instance.getToken();
        await db.rpc('togli_telefono_admin', params: {'p_token': token});
      } else {
        await db
            .from('preferenze_utente')
            .update({'token_push': null})
            .eq('utente_id', db.auth.currentUser!.id);
      }
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Token non cancellato: $e');
    }
  }

  static Future<void> _salva(String? token) async {
    final io = db.auth.currentUser;
    if (token == null || io == null) return;
    try {
      if (_admin) {
        await db.rpc('registra_telefono_admin', params: {'p_token': token});
        return;
      }
      await db
          .from('preferenze_utente')
          .update({'token_push': token})
          .eq('utente_id', io.id);
    } catch (e) {
      debugPrint('Token non salvato: $e');
    }
  }

  /// Dopo una segnalazione: avvisa l'amministratore. Se non riesce, la
  /// segnalazione resta comunque nel suo elenco.
  static Future<void> avvisaSegnalazione(Object? id) async {
    try {
      await db.functions.invoke('invia-push', body: {'segnalazione': id});
    } catch (e) {
      debugPrint('Amministratore non avvisato: $e');
    }
  }

  /// Mail standard da noreply@jampa.it a chi viene sospeso (tabella 'negozi' o
  /// 'profili'). Restituisce false se non è partita.
  static Future<bool> mailSospensione(String tabella, String id) async {
    try {
      final r = await db.functions.invoke(
        'invia-push',
        body: {
          'sospensione': {'tabella': tabella, 'id': id},
        },
      );
      return r.data is Map && r.data['inviata'] == true;
    } catch (e) {
      debugPrint('Mail non inviata: $e');
      return false;
    }
  }

  /// Dopo invia_promozione: chiede al server di mandare le push ai telefoni.
  /// Se non riesce, le promozioni restano comunque nella lista dell'app.
  static Future<int?> inviaPromozione(String promozioneId) async {
    try {
      final r = await db.functions.invoke(
        'invia-push',
        body: {'promozione': promozioneId},
      );
      final dati = r.data;
      return dati is Map ? dati['inviate'] as int? : null;
    } catch (e) {
      debugPrint('Push non inviate: $e');
      return null;
    }
  }
}
