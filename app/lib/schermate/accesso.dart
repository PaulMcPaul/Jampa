import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../main.dart';
import '../posizione.dart';
import '../privacy.dart';
import '../push.dart';
import 'admin.dart';
import 'negoziante.dart';
import 'password.dart';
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
  final _ripeti = TextEditingController();
  bool _registrazione = false;
  bool _vedi = false;
  bool _attendi = false;
  bool _accetto = false; // età e informativa (obbligatorio)
  bool _termini = false; // termini d'uso (obbligatorio)
  bool _articoli = false; // articoli approvati a parte, solo negozianti
  bool _promozioni = false; // consenso facoltativo, solo clienti

  @override
  void initState() {
    super.initState();
    if (db.auth.currentUser != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _entra());
    }
  }

  /// Controlli prima di creare l'account: nome, email, password uguali.
  String? _controlla() {
    if (_nome.text.trim().isEmpty) return 'Scrivi nome e cognome';
    if (!_email.text.trim().contains('@')) return 'Email non valida';
    if (_password.text.length < 6) {
      return 'La password deve avere almeno 6 caratteri';
    }
    if (_password.text != _ripeti.text) {
      return 'Le due password non sono uguali: riscrivile';
    }
    if (!_accetto) {
      return 'Per registrarti conferma di avere almeno $etaMinima anni e di aver '
          'letto l\'informativa privacy';
    }
    if (!_termini || (widget.ruolo == 'negoziante' && !_articoli)) {
      return 'Per registrarti devi accettare i termini d\'uso';
    }
    return null;
  }

  Future<void> _invia() async {
    if (_registrazione) {
      final errore = _controlla();
      if (errore != null) {
        avviso(context, errore);
        return;
      }
    }
    setState(() => _attendi = true);
    try {
      if (_registrazione) {
        await db.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: {
            'ruolo': widget.ruolo,
            'nome': _nome.text.trim(),
            'informativa': informativaVersione,
            'termini': terminiVersione,
            if (widget.ruolo == 'utente') 'promozioni': _promozioni,
          },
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

  /// Nuova password con il codice via mail, poi entra direttamente.
  Future<void> _dimenticata() async {
    final cambiata = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PasswordDimenticataPage(email: _email.text.trim()),
      ),
    );
    if (cambiata != true || !mounted) return;
    try {
      await _entra();
    } catch (e) {
      if (mounted) avviso(context, e);
    }
  }

  /// Apre la pagina giusta in base al ruolo salvato nel database.
  Future<void> _entra() async {
    final profilo = await db
        .from('profili')
        .select('ruolo, sospeso, informativa_versione, termini_versione')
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
    final accettata = await controllaDocumenti(
      context,
      profilo['ruolo'] as String,
      informativa: profilo['informativa_versione'] as String?,
      termini: profilo['termini_versione'] as String?,
    );
    if (!mounted) return;
    if (!accettata) {
      // Dalla richiesta si può anche eliminare l'account: allora è già uscito.
      if (db.auth.currentUser == null) return;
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
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => AreaAccount(child: pagina)),
    );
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
            obscureText: !_vedi,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: _registrazione ? 'Almeno 6 caratteri' : null,
              suffixIcon: IconButton(
                tooltip: _vedi ? 'Nascondi password' : 'Mostra password',
                icon: Icon(_vedi ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _vedi = !_vedi),
              ),
            ),
          ),
          if (_registrazione)
            TextField(
              controller: _ripeti,
              obscureText: !_vedi,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Ripeti password',
                errorText:
                    _ripeti.text.isNotEmpty && _ripeti.text != _password.text
                    ? 'Le password non sono uguali'
                    : null,
              ),
            ),
          if (_registrazione) ...[
            const SizedBox(height: 16),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _accetto,
              onChanged: (v) => setState(() => _accetto = v == true),
              title: Text(
                widget.ruolo == 'negoziante'
                    ? 'Ho almeno $etaMinima anni, agisco per conto del negozio e '
                          'ho letto l\'informativa privacy. Nome, indirizzo, '
                          'telefono e foto del negozio saranno visibili a '
                          'tutti gli utenti di Jampa.'
                    : 'Ho almeno $etaMinima anni e ho letto l\'informativa privacy',
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _termini,
              onChanged: (v) => setState(() => _termini = v == true),
              title: const Text('Accetto i termini d\'uso'),
            ),
            if (widget.ruolo == 'negoziante')
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _articoli,
                onChanged: (v) => setState(() => _articoli = v == true),
                title: const Text(articoliNegozianti),
              ),
            if (widget.ruolo == 'utente')
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _promozioni,
                onChanged: (v) => setState(() => _promozioni = v == true),
                title: const Text(
                  'Voglio ricevere notifiche con le offerte dei negozi vicino '
                  'a me, scelte in base alla mia posizione e alle categorie '
                  'che preferisco (facoltativo)',
                ),
                subtitle: const Text(
                  'Puoi cambiare idea quando vuoi dal Profilo',
                ),
              ),
            Wrap(
              children: [
                TextButton(
                  onPressed: () => apriInformativa(context),
                  child: const Text('Leggi l\'informativa privacy'),
                ),
                TextButton(
                  onPressed: () => apriTermini(context),
                  child: const Text('Leggi i termini d\'uso'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _attendi ? null : _invia,
            child: Text(_registrazione ? 'Crea account' : 'Entra'),
          ),
          if (!_registrazione)
            TextButton(
              onPressed: _attendi ? null : _dimenticata,
              child: const Text('Password dimenticata?'),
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

/// Esce dall'account e torna alla homepage.
Future<void> disconnetti(BuildContext context) async {
  final navigatore = Navigator.of(context);
  await Posizione.ferma();
  await Push.cancella();
  try {
    await db.auth.signOut();
  } catch (e) {
    // Senza rete l'account è comunque già tolto da questo dispositivo.
    debugPrint('Uscita non comunicata al server: $e');
  }
  if (navigatore.mounted) navigatore.popUntil((r) => r.isFirst);
}

/// Avvolge le pagine di un account connesso: tornando alla homepage con la
/// freccia (o il tasto indietro del telefono e del browser) chiede se uscire.
class AreaAccount extends StatefulWidget {
  const AreaAccount({super.key, required this.child});
  final Widget child;

  @override
  State<AreaAccount> createState() => _AreaAccountState();
}

class _AreaAccountState extends State<AreaAccount> {
  bool _uscita = false;

  Future<void> _chiedi() async {
    if (_uscita) return;
    _uscita = true;
    final esci = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Vuoi uscire dall\'account?'),
        content: const Text(
          'Per tornare alla homepage devi disconnetterti dal tuo account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sì'),
          ),
        ],
      ),
    );
    if (esci == true && mounted) await disconnetti(context);
    _uscita = false;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (uscito, _) {
      if (!uscito) _chiedi();
    },
    child: widget.child,
  );
}

/// Tasto "Esci" per tutte le aree.
class EsciButton extends StatelessWidget {
  const EsciButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Esci',
    icon: const Icon(Icons.logout),
    onPressed: () => disconnetti(context),
  );
}
