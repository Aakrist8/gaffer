import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/club_badge.dart';
import '../../app/widgets/player_card.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';
import '../../data/models/player.dart';
import '../../data/repositories/seed_repository.dart';

class PlayersScreen extends ConsumerWidget {
  const PlayersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final seed = ref.watch(seedDataProvider);

    return Scaffold(
      body: SafeArea(
        child: seed.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _ErrorState(error: error),
          data: (data) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            children: [
              Text('The pool', style: text.displaySmall),
              const SizedBox(height: 8),
              Text(
                '${data.players.length} players across ${data.clubs.length} '
                'all-time clubs. Ratings are derived from six attributes — '
                'the same card everyone sees in a draft.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Text('Top rated', style: text.titleMedium),
                  const Spacer(),
                  const TagPill('Elite ≥ 88', tone: TagTone.lime),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 268,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: data.bestPlayers(8).length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final player = data.bestPlayers(8)[index];
                    return SizedBox(
                      width: 238,
                      child: PlayerCard(
                        player: player,
                        club: data.clubById(player.clubId),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 28),
              Text('Clubs', style: text.titleMedium),
              const SizedBox(height: 12),
              SectionCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (var i = 0; i < data.clubs.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _ClubRow(
                        club: data.clubs[i],
                        count: data.playersOfClub(data.clubs[i].id).length,
                        best: data.playersOfClub(data.clubs[i].id).isEmpty
                            ? null
                            : (data.playersOfClub(data.clubs[i].id).toList()
                                    ..sort(
                                      (a, b) => b.overall.compareTo(a.overall),
                                    ))
                                  .first,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: GafferColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: GafferColors.outline),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.gavel_outlined,
                      size: 16,
                      color: GafferColors.muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Our own attribute estimates. Names, clubs and career '
                        'facts only — original badges, no photographs, no '
                        'copied ratings.',
                        style: text.bodySmall?.copyWith(
                          color: GafferColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClubRow extends StatelessWidget {
  const _ClubRow({required this.club, required this.count, required this.best});

  final Club club;
  final int count;
  final Player? best;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          ClubBadge(club: club, size: 38, showShort: false),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(club.name, style: text.titleSmall),
                Text(
                  '$count players · est. ${club.founded}',
                  style: text.bodySmall?.copyWith(color: GafferColors.muted),
                ),
              ],
            ),
          ),
          if (best != null)
            Text(
              'Best: ${best!.name} ${best!.overall}',
              style: const TextStyle(
                color: GafferColors.steel,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SectionCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TagPill('Data error', tone: TagTone.danger),
              const SizedBox(height: 14),
              Text('Could not load the player pool', style: text.titleLarge),
              const SizedBox(height: 8),
              SelectableText('$error', style: text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
