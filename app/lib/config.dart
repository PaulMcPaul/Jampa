/// Collegamento a Supabase.
/// Indirizzo e chiave pubblica (Publishable key) del progetto sono già qui:
/// la Publishable key è fatta per stare nell'app. Per usarne un'altra:
///   flutter run --dart-define=SUPABASE_KEY=la_tua_chiave
/// Non usare MAI qui la chiave segreta / service_role.
const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://kfvcgajuvbuzcmzjwdll.supabase.co',
);
const supabaseKey = String.fromEnvironment(
  'SUPABASE_KEY',
  defaultValue: 'sb_publishable_iaraCqHvEkv1BevrMMMD7Q_pjt32c1r',
);

/// Nel sito: ricerca degli indirizzi e mappe (segnaposto del negozio e negozi
/// vicini) di OpenStreetMap. Si possono cambiare con --dart-define se un domani
/// si passa a un fornitore a pagamento.
const nominatimUrl = String.fromEnvironment(
  'NOMINATIM_URL',
  defaultValue: 'https://nominatim.openstreetmap.org',
);
const mappaWebUrl = String.fromEnvironment(
  'MAPPA_WEB_URL',
  defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
);

/// Blu del logo Jampa.
const jampaBlu = 0xFF3D69AA;

/// Privacy: versione dell'informativa in vigore (cambiandola, a tutti gli
/// account viene chiesto di accettarla di nuovo) e indirizzo dove si legge.
const informativaVersione = '2026-12-22c';
const informativaUrl = String.fromEnvironment(
  'INFORMATIVA_URL',
  defaultValue: 'https://jampa.it/privacy',
);

/// Termini d'uso: come sopra, versione in vigore e indirizzo.
const terminiVersione = '2026-12-22c';
const terminiUrl = String.fromEnvironment(
  'TERMINI_URL',
  defaultValue: 'https://jampa.it/termini',
);

/// Età minima per registrarsi, clienti e negozianti: tra i negozi ci sono
/// anche enoteche e rivenditori di alcolici. Se cambia, alza anche
/// informativaVersione: così la conferma viene richiesta a tutti.
const etaMinima = 18;
