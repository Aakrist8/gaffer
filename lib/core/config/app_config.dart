import 'package:flutter/foundation.dart';

/// Compile-time configuration, injected at build time with
/// `--dart-define-from-file=dart_defines.json`.
///
/// The publishable (anon) key is safe to ship inside a client app because
/// Row Level Security decides what it can actually reach. The secret /
/// service-role key must never appear in this project.
abstract final class AppConfig {
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  static bool get usesPublishableKey =>
      supabaseAnonKey.startsWith('sb_publishable_');

  /// Host only, safe to show in the UI for diagnostics.
  static String get supabaseHost {
    if (supabaseUrl.isEmpty) return 'not configured';
    return Uri.tryParse(supabaseUrl)?.host ?? supabaseUrl;
  }

  static String get buildMode => kReleaseMode ? 'release' : 'debug';
}
