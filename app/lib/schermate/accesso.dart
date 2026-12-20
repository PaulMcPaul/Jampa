import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../posizione.dart';
import '../push.dart';
import 'admin.dart';
import 'negoziante.dart';
import 'utente.dart';

/// Entra o registrati. Il ruolo scelto va al database alla registrazione
/// (l'amministratore non si può registrare: si nomina dall'editor SQL).
class AccessoPage extends StatefulWidget {
  const AccessoPage({super.key, required this.ruolo});
  final String ruolo;

  @override
  State<AccessoPage> createState() => _AccessoPageState();
}

class _AccessoPageState extends State<AccessoPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _nome = TextEditingController();
  bool _registrazione = false;
  bool _attendi = false;

  @override
  void initState() {
    super.initState();
    if (db.auth.currentUser != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _entra());
    }
  }

  Future<void> _invia() async {
    setState(() => _attendi = true);
    try {
      if (_registrazione) {
        await db.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: {'ruolo': widget.ruolo, 'nome': _nome.text.trim()},
        );
        if (db.auth.currentSession == null) {
          if (mounted) {
            avviso(
              context,
              'Controlla la posta per confermare l\'email, poi entra.',
            );
          }
          setState(() => _registrazione = false);
          return;
        }
      } else {
        await db.auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
      await _entra();
    } catch (e) {
      if (mounted) avviso(context, e);
    } finally {
      if (mounted) setState(() => _attendi = false);
    }
  }

  /// Apre la pagina giusta in base al ruolo salvato nel database.
  Future<void> _entra() async {
    final profilo = await db
        .from('profili')
        .select('ruolo, sospeso')
        .eq('id', db.auth.currentUser!.id)
        .single();
    if (!mounted) return;
    if (profilo['sospeso'] == true) {
      avviso(context, 'Account sospeso. Scrivi all\'assistenza Jampa.');
      await Posizione.ferma();
      await Push.cancella();
      await db.auth.signOut();
      return;
    }
    final Widget pagina = switch (profilo['ruolo']) {
      'admin' => const AdminPage(),
      'negoziante' => const NegoziantePage(),
      _ => const UtentePage(),
    };
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => pagina));
  }

  @override
  Widget build(BuildContext context) {
    final titolo = {
      'negoziante': 'Area negoziante',
      'utente': 'Area utente',
      'admin': 'Accesso amministratore',
    }[widget.ruolo]!;
    return Scaffold(
      appBar: AppBar(title: Text(titolo)),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (_registrazione)
            TextField(
              controller: _nome,
              decoration: const InputDecoration(labelText: 'Nome e cognome'),
            ),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _attendi ? null : _invia,
            child: Text(_registrazione ? 'Crea account' : 'Entra'),
          ),
          if (widget.ruolo != 'admin')
            TextButton(
              onPressed: () => setState(() => _registrazione = !_registrazione),
              child: Text(
                _registrazione
                    ? 'Hai già un account? Entra'
                    : 'Non hai un account? Registrati',
              ),
            ),
        ],
      ),
    );
  }
}

/// Tasto "Esci" per tutte le aree.
class EsciButton extends StatelessWidget {
  const EsciButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Esci',
    icon: const Icon(Icons.logout),
    onPressed: () async {
      await Posizione.ferma();
      await Push.cancella();
      await db.auth.signOut();
      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    },
  );
}
