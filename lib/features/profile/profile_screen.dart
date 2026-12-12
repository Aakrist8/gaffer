import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';
import '../../core/config/app_config.dart';
import '../../core/supabase/supabase_bootstrap.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final client = ref.watch(supabaseClientProvider);
    final user = client?.auth.currentUser;
    final session = client?.auth.currentSession;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            Text('Profile', style: text.displaySmall),
            const SizedBox(height: 8),
            Text(
              'Your guest identity keeps every draft, XI and result tied to '
              'you — no email required.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 24),
            SectionCard(
              highlight: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: GafferColors.lime.withValues(
                          alpha: 0.15,
                        ),
                        child: const Icon(
                          Icons.person,
                          color: GafferColors.lime,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user == null ? 'No session' : 'Guest gaffer',
                              style: text.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user == null ? '—' : 'Anonymous account',
                              style: text.bodySmall?.copyWith(
                                color: GafferColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TagPill(
                        user == null ? 'Offline' : 'Active',
                        tone: user == null ? TagTone.danger : TagTone.lime,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Divider(),
                  const SizedBox(height: 16),
                  _Field(
                    label: 'User ID',
                    value: user?.id ?? 'not signed in',
                    selectable: true,
                  ),
                  _Field(label: 'Created', value: user?.createdAt ?? '—'),
                  _Field(
                    label: 'Session expires',
                    value: session == null
                        ? '—'
                        : DateTime.fromMillisecondsSinceEpoch(
                            session.expiresAt! * 1000,
                          ).toLocal().toString(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Connection', style: text.titleMedium),
                  const SizedBox(height: 14),
                  _Field(label: 'Supabase host', value: AppConfig.supabaseHost),
                  _Field(
                    label: 'Key type',
                    value: AppConfig.usesPublishableKey
                        ? 'publishable (client-safe)'
                        : 'legacy anon',
                  ),
                  _Field(label: 'Build', value: AppConfig.buildMode),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Coming next', style: text.titleMedium),
                      const Spacer(),
                      const TagPill('Phase 5'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Email or Google sign-in so your guest history survives a '
                    'cleared browser. Until then, keep this browser for drafts.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () => ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text('Account linking arrives in Phase 5.'),
                        ),
                      ),
                    icon: const Icon(Icons.alternate_email, size: 18),
                    label: const Text('Link an account'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.value,
    this.selectable = false,
  });

  final String label;
  final String value;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: GafferColors.ink,
      fontFamily: selectable ? 'monospace' : null,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: GafferColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 4),
          selectable
              ? SelectableText(value, style: style)
              : Text(value, style: style),
        ],
      ),
    );
  }
}
