import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../main.dart';

/// Password dimenticata, in due passi: si chiede un codice via mail, poi si
/// scrive il codice con la nuova password. Il codice (al posto di un link)
/// funziona uguale nell'app e nel sito, anche se la mail si apre altrove.
/// Alla fine torna `true` e l'account è già connesso.
class PasswordDimenticataPage extends StatefulWidget {
  const PasswordDimenticataPage({super.key, this.email = ''});
  final String email;

  @override
  State<PasswordDimenticataPage> createState() =>
      _PasswordDimenticataPageState();
}

class _PasswordDimenticataPageState extends State<PasswordDimenticataPage> {
  late final _email = TextEditingController(text: widget.email);
  final _codice = TextEditingController();
  final _password = TextEditingController();
  final _ripeti = TextEditingController();
  bool _inviato = false;
  bool _vedi = false;
  bool _attendi = false;

  /// Il codice vale una volta sola: se è già stato accettato ma la password
  /// viene rifiutata, al secondo tentativo non va controllato di nuovo.
  bool _codiceOk = false;
  bool _finito = false;

  @override
  void dispose() {
    // Uscito a metà: il codice ha già aperto l'account, che va richiuso.
    if (_codiceOk && !_finito) {
      db.auth.signOut(scope: SignOutScope.local).ignore();
    }
    _email.dispose();
    _codice.dispose();
    _password.dispose();
    _ripeti.dispose();
    super.dispose();
  }

  Future<void> _esegui(Future<void> Function() azione) async {
    setState(() => _attendi = true);
    try {
      await azione();
    } catch (e) {
      if (mounted) avviso(context, e);
    } finally {
      if (mounted) setState(() => _attendi = false);
    }
  }

  Future<void> _mandaCodice() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      avviso(context, 'Email non valida');
      return;
    }
    await _esegui(() async {
      await db.auth.resetPasswordForEmail(email);
      if (!mounted) return;
      _codice.clear();
      setState(() => _inviato = true);
      // Supabase non dice se l'account esiste: non lo diciamo neanche noi.
      avviso(context, 'Se $email è registrata, riceverai un codice via mail.');
    });
  }

  String? _controlla() {
    if (_codice.text.trim().isEmpty) return 'Scrivi il codice ricevuto via mail';
    if (_password.text.length < 6) {
      return 'La password deve avere almeno 6 caratteri';
    }
    if (_password.text != _ripeti.text) {
      return 'Le due password non sono uguali: riscrivile';
    }
    return null;
  }

  Future<void> _salva() async {
    final errore = _controlla();
    if (errore != null) {
      avviso(context, errore);
      return;
    }
    await _esegui(() async {
      if (!_codiceOk) {
        await db.auth.verifyOTP(
          email: _email.text.trim(),
          token: _codice.text.trim(),
          type: OtpType.recovery,
        );
        _codiceOk = true;
      }
      if (!mounted) return;
      await db.auth.updateUser(UserAttributes(password: _password.text));
      _finito = true;
      if (!mounted) return;
      avviso(context, 'Password cambiata.');
      Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Password dimenticata')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: _inviato ? _passoPassword() : _passoEmail(),
    ),
  );

  List<Widget> _passoEmail() => [
    const Text(
      'Scrivi l\'email del tuo account: ti mandiamo un codice per scegliere '
      'una nuova password.',
    ),
    TextField(
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      decoration: const InputDecoration(labelText: 'Email'),
    ),
    const SizedBox(height: 24),
    FilledButton(
      onPressed: _attendi ? null : _mandaCodice,
      child: const Text('Mandami il codice'),
    ),
  ];

  List<Widget> _passoPassword() => [
    Text(
      'Apri la mail inviata a ${_email.text.trim()} e copia qui il codice. '
      'Se non la trovi, guarda nello spam.',
    ),
    TextField(
      controller: _codice,
      enabled: !_codiceOk,
      keyboardType: TextInputType.number,
      decoration: const InputDecoration(labelText: 'Codice'),
    ),
    TextField(
      controller: _password,
      obscureText: !_vedi,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: 'Nuova password',
        helperText: 'Almeno 6 caratteri',
        suffixIcon: IconButton(
          tooltip: _vedi ? 'Nascondi password' : 'Mostra password',
          icon: Icon(_vedi ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _vedi = !_vedi),
        ),
      ),
    ),
    TextField(
      controller: _ripeti,
      obscureText: !_vedi,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: 'Ripeti nuova password',
        errorText: _ripeti.text.isNotEmpty && _ripeti.text != _password.text
            ? 'Le password non sono uguali'
            : null,
      ),
    ),
    const SizedBox(height: 24),
    FilledButton(
      onPressed: _attendi ? null : _salva,
      child: const Text('Salva la nuova password'),
    ),
    if (!_codiceOk) ...[
      TextButton(
        onPressed: _attendi ? null : _mandaCodice,
        child: const Text('Mandami un altro codice'),
      ),
      TextButton(
        onPressed: _attendi ? null : () => setState(() => _inviato = false),
        child: const Text('Ho sbagliato email'),
      ),
    ],
  ];
}
