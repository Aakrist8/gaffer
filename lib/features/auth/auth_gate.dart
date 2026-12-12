import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/theme.dart';
import '../../app/widgets/brand_mark.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';
import '../../core/supabase/supabase_bootstrap.dart';
import 'auth_providers.dart';
import 'setup_required_screen.dart';

/// Blocks the app until there is a Supabase session. Guests are signed in
/// anonymously on first launch, so there is no signup wall.
class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  bool _busy = false;
  bool _tried = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureGuestSession());
  }

  Future<void> _ensureGuestSession({bool force = false}) async {
    final client = ref.read(supabaseClientProvider);
    if (client == null || _busy) return;
    if (!force && (_tried || client.auth.currentSession != null)) return;

    _tried = true;
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await client.auth.signInAnonymously();
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not reach Supabase. Check that anonymous sign-ins are enabled for this project.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = ref.watch(supabaseClientProvider);
    if (client == null) return const SetupRequiredScreen();

    final auth = ref.watch(authStateProvider);
    final session = auth.value?.session ?? client.auth.currentSession;
    if (session != null) return widget.child;

    return _GuestSplash(
      busy: _busy,
      error: _error ?? auth.error?.toString(),
      onRetry: () => _ensureGuestSession(force: true),
    );
  }
}

class _GuestSplash extends StatelessWidget {
  const _GuestSplash({
    required this.busy,
    required this.error,
    required this.onRetry,
  });

  final bool busy;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SectionCard(
              highlight: error == null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const BrandMark(),
                  const SizedBox(height: 24),
                  Text(
                    error == null
                        ? 'Setting up your guest locker'
                        : 'Guest sign-in failed',
                    style: text.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    error ??
                        'No account needed. You get a guest identity that follows you through every draft.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  if (error != null) ...[
                    const TagPill('Action needed', tone: TagTone.danger),
                    const SizedBox(height: 16),
                  ],
                  if (busy || error == null)
                    const LinearProgressIndicator(minHeight: 3)
                  else
                    FilledButton(
                      onPressed: onRetry,
                      child: const Text('Continue as guest'),
                    ),
                  if (busy) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Creating your anonymous Supabase user…',
                      style: text.bodySmall?.copyWith(
                        color: GafferColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
