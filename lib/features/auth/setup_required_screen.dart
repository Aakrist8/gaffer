import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../app/widgets/brand_mark.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';

/// Shown when the build has no Supabase credentials baked in.
class SetupRequiredScreen extends StatelessWidget {
  const SetupRequiredScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const BrandMark(),
                  const SizedBox(height: 24),
                  const TagPill('Setup required', tone: TagTone.warning),
                  const SizedBox(height: 14),
                  Text('Connect a Supabase project', style: text.headlineSmall),
                  const SizedBox(height: 10),
                  Text(
                    '1. Create a project at supabase.com\n'
                    '2. Enable Authentication → Providers → Anonymous sign-ins\n'
                    '3. Copy the Project URL and publishable key',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: GafferColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: GafferColors.outline),
                    ),
                    child: const SelectableText(
                      'flutter run -d chrome \\\n'
                      '  --dart-define-from-file=dart_defines.json',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: GafferColors.steel,
                        height: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Copy dart_defines.example.json to dart_defines.json and paste your values. The file is gitignored.',
                    style: text.bodySmall?.copyWith(color: GafferColors.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
