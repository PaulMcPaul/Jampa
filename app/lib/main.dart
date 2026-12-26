import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'push.dart';
import 'schermate/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseKey.isEmpty) {
    runApp(const _ChiaveMancante());
    return;
  }
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  await Push.inizializza();
  runApp(const JampaApp());
}

SupabaseClient get db => Supabase.instance.client;

/// Per mostrare avvisi anche fuori da una schermata (es. push arrivata).
final messaggi = GlobalKey<ScaffoldMessengerState>();

/// Per aprire una pagina toccando una notifica.
final navigatore = GlobalKey<NavigatorState>();

void avvisoGlobale(String testo) => messaggi.currentState?.showSnackBar(
  SnackBar(content: Text(testo), duration: const Duration(seconds: 6)),
);

class JampaApp extends StatelessWidget {
  const JampaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Jampa',
      scaffoldMessengerKey: messaggi,
      navigatorKey: navigatore,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(jampaBlu)),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(jampaBlu),
          foregroundColor: Colors.white,
        ),
      ),
      home: const HomePage(),
    );
  }
}

class _ChiaveMancante extends StatelessWidget {
  const _ChiaveMancante();

  @override
  Widget build(BuildContext context) => const MaterialApp(
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Manca la chiave di Supabase.\n'
            'Avvia con: flutter run --dart-define=SUPABASE_KEY=...',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
}

/// Gli errori di accesso arrivano da Supabase in inglese: qui i più comuni.
String erroreAccesso(AuthException e) => switch (e.code) {
  'invalid_credentials' => 'Email o password sbagliate.',
  'email_not_confirmed' =>
    'Devi prima confermare l\'email: apri il link nella mail di Jampa.',
  'user_already_exists' ||
  'email_exists' => 'Questa email è già registrata: entra.',
  'otp_expired' => 'Codice sbagliato o scaduto. Fattene mandare un altro.',
  'same_password' => 'La nuova password è uguale a quella vecchia.',
  'weak_password' => 'Password troppo debole: scegline una più lunga.',
  'over_email_send_rate_limit' ||
  'over_request_rate_limit' => 'Troppe richieste: aspetta un po\' e riprova.',
  'email_address_invalid' => 'Email non valida',
  'email_address_not_authorized' =>
    'Non riusciamo a mandare mail a questo indirizzo. Scrivi all\'assistenza '
        'Jampa.',
  _ => e.message,
};

String messaggioErrore(Object errore) => switch (errore) {
  PostgrestException e => e.message,
  AuthException e => erroreAccesso(e),
  StorageException e => e.message,
  _ => errore.toString(),
};

/// Mostra un messaggio in basso (anche gli errori del database, già in italiano).
void avviso(BuildContext context, Object messaggio) {
  final testo = messaggioErrore(messaggio);
  // Solo l'ultimo messaggio: quelli vecchi in coda confondono.
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(testo)));
}
