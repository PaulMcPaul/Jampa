import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'main.dart';

/// Notifiche push (Firebase Cloud Messaging), solo nell'app Android.
///
/// Se il file android/app/google-services.json non c'era quando è stato
/// costruito l'APK, Firebase non parte: l'app funziona lo stesso, solo senza push.
class Push {
  Push._();

  static bool _pronto = false;
  static bool _ascolto = false;

  /// Cresce di 1 a ogni promozione arrivata: la lista promozioni si ricarica.
  static final arrivate = ValueNotifier<int>(0);

  /// Da chiamare una volta all'avvio dell'app.
  static Future<void> inizializza() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp();
      _pronto = true;
    } catch (e) {
      debugPrint('Firebase non configurato, niente push: $e');
    }
  }

  /// Chiede il permesso di mostrare notifiche e salva il token del telefono
  /// nelle preferenze dell'utente, così il server sa dove mandare le promozioni.
  static Future<void> registra() async {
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
    // Toccata la notifica con l'app in secondo piano.
    FirebaseMessaging.onMessageOpenedApp.listen((_) => arrivate.value++);
  }

  /// All'uscita: il telefono non deve più ricevere le promozioni di questo account.
  static Future<void> cancella() async {
    if (!_pronto || db.auth.currentUser == null) return;
    try {
      await db
          .from('preferenze_utente')
          .update({'token_push': null})
          .eq('utente_id', db.auth.currentUser!.id);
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
      await db
          .from('preferenze_utente')
          .update({'token_push': token})
          .eq('utente_id', io.id);
    } catch (e) {
      debugPrint('Token non salvato: $e');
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
