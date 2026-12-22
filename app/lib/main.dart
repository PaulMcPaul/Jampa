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

/// Mostra un messaggio in basso (anche gli errori del database, già in italiano).
void avviso(BuildContext context, Object messaggio) {
  var testo = messaggio.toString();
  if (messaggio is PostgrestException) testo = messaggio.message;
  if (messaggio is AuthException) testo = messaggio.message;
  // Solo l'ultimo messaggio: quelli vecchi in coda confondono.
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(testo)));
}
