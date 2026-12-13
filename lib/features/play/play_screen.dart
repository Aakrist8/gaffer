import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/brand_mark.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tactical_pitch.dart';
import '../../app/widgets/tag_pill.dart';
import '../../data/repositories/seed_repository.dart';
import '../squad/formation.dart';

class PlayScreen extends ConsumerWidget {
  const PlayScreen({super.key});

  static const _steps = [
    ('01', 'Spin for order', 'The wheel decides who picks first.'),
    ('02', 'Choose a position', 'Claim the slot your XI still needs.'),
    ('03', 'Club roulette', 'Land a giant, take their best.'),
    ('04', 'Sim the bracket', 'Byes, upsets, one champion.'),
  ];

  void _showJoinDialog(BuildContext context) {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: GafferColors.surface,
        title: const Text('Join with a code'),
        content: TextField(
          controller: controller,
          maxLength: 6,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          style: const TextStyle(
            fontFamily: 'monospace',
            letterSpacing: 4,
            color: GafferColors.lime,
            fontWeight: FontWeight.w700,
          ),
          decoration: const InputDecoration(
            hintText: 'ABC123',
            counterText: '',
            filled: true,
            fillColor: GafferColors.background,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
              borderSide: BorderSide(color: GafferColors.outline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
              borderSide: BorderSide(color: GafferColors.outline),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final code = controller.text.trim().toUpperCase();
              Navigator.pop(dialogContext);
              if (code.isNotEmpty) context.go('/join/$code');
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Row(
              children: [
                const BrandMark(),
                const Spacer(),
                TagPill('Phase 0', tone: TagTone.lime),
              ],
            ),
            const SizedBox(height: 28),
            Text('Draft night', style: text.displaySmall),
            const SizedBox(height: 10),
            Text(
              'Ten friends, one trophy. Build the greatest XI ever assembled, '
              'then let the engine settle it.',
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
                      const TagPill('Live rooms', tone: TagTone.lime),
                      const Spacer(),
                      Text(
                        '2-10 players',
                        style: text.bodySmall?.copyWith(
                          color: GafferColors.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Start a draft', style: text.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    'Share a code, spin the order wheel, and take turns '
                    'building an XI from all-time club squads.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => context.go('/rooms/create'),
                    icon: const Icon(Icons.add_circle_outline, size: 20),
                    label: const Text('Create a room'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => _showJoinDialog(context),
                    icon: const Icon(Icons.login, size: 20),
                    label: const Text('Join with a code'),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Icon(
                        Icons.info_outline,
                        size: 15,
                        color: GafferColors.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Offline practice drops in once the draft engine exists.',
                          style: text.bodySmall?.copyWith(
                            color: GafferColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 26),
            Text('How a draft runs', style: text.titleMedium),
            const SizedBox(height: 14),
            for (final (i, step) in _steps.indexed) ...[
              _StepRow(
                number: step.$1,
                title: step.$2,
                body: step.$3,
                isLast: i == _steps.length - 1,
              ),
            ],
            const SizedBox(height: 18),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Build status', style: text.titleMedium),
                      const Spacer(),
                      const TagPill('Session 1'),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const _StatusLine(
                    label: 'Scaffold, theme, navigation',
                    done: true,
                  ),
                  const _StatusLine(label: 'Supabase guest auth', done: true),
                  const _StatusLine(
                    label: '8-club pool + player cards',
                    done: true,
                  ),
                  const _StatusLine(label: 'Online rooms + lobby', done: true),
                  const _StatusLine(label: 'Draft engine', done: false),
                  const _StatusLine(
                    label: 'Tournament simulation',
                    done: false,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            const _DraftRoomPreview(),
          ],
        ),
      ),
    );
  }
}

class _DraftRoomPreview extends ConsumerWidget {
  const _DraftRoomPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final seed = ref.watch(seedDataProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Draft room preview', style: text.titleMedium),
            const Spacer(),
            const TagPill('4-3-3'),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Best available XI from the bundled pool. The live version adds '
          'the order wheel, countdown timer and selection panel in Session 3.',
          style: text.bodySmall,
        ),
        const SizedBox(height: 14),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: seed.when(
              loading: () => Container(
                height: 520,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFF122019),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: GafferColors.outline),
                ),
                child: const CircularProgressIndicator(),
              ),
              error: (error, _) => Text('Pool failed to load: $error'),
              data: (data) {
                const formation = Formation.fourThreeThree;
                final bySlot = data.bestXiFor({
                  for (final slot in formation.slots) slot.id: slot.position,
                });
                return TacticalPitch(
                  formation: formation,
                  playersBySlot: {
                    for (final slot in formation.slots)
                      slot.id: bySlot[slot.id],
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.number,
    required this.title,
    required this.body,
    required this.isLast,
  });

  final String number;
  final String title;
  final String body;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: GafferColors.surfaceHigh,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: GafferColors.outline),
            ),
            child: Text(
              number,
              style: const TextStyle(
                color: GafferColors.lime,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                const SizedBox(height: 2),
                Text(body, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle : Icons.circle_outlined,
            size: 16,
            color: done ? GafferColors.lime : GafferColors.outline,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: done ? GafferColors.ink : GafferColors.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
