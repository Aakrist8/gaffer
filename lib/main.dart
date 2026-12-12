import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/supabase/supabase_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final client = await bootstrapSupabase();

  runApp(
    ProviderScope(
      overrides: [supabaseClientProvider.overrideWithValue(client)],
      child: const GafferApp(),
    ),
  );
}
