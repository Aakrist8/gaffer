import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

/// Overridden once in `main()` with the live client (or `null` when the
/// build is missing its dart-defines).
final supabaseClientProvider = Provider<SupabaseClient?>((ref) => null);

/// Boots Supabase, or returns `null` when credentials are absent so the app
/// can show a setup screen instead of crashing.
Future<SupabaseClient?> bootstrapSupabase() async {
  if (!AppConfig.isConfigured) return null;

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseAnonKey,
    debug: false,
  );

  return Supabase.instance.client;
}
