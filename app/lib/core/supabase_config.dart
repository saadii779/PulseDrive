/// Supabase keys, passed at build time and never written in the code:
///
///   flutter run --dart-define-from-file=supabase.json
///
/// `supabase.json` is git-ignored; copy `supabase.example.json` to make it.
/// Without it the app builds and runs with accounts switched off.
abstract final class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static bool get isSet => url.isNotEmpty && publishableKey.isNotEmpty;
}
