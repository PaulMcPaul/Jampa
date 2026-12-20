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

/// Blu del logo Jampa.
const jampaBlu = 0xFF3D69AA;
