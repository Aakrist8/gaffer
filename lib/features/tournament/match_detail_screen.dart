import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';
import '../../data/models/match.dart';
import '../../data/models/player.dart';
import '../../data/models/room.dart';
import '../../data/repositories/draft_repository.dart';
import '../../data/repositories/room_repository.dart';
import '../../data/repositories/tournament_repository.dart';

class MatchDetailScreen extends ConsumerStatefulWidget {
  const MatchDetailScreen({
    super.key,
    required this.roomId,
    required this.matchId,
  });

  final String roomId;
  final String matchId;

  @override
  ConsumerState<MatchDetailScreen> createState() => _MatchDetailScreenState();
}

class _MatchDetailScreenState extends ConsumerState<MatchDetailScreen> {
  bool _busy = false;
  bool? _verified;

  Future<void> _startLive() async {
    final router = GoRouter.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(tournamentRepositoryProvider).startLive(widget.matchId);
      if (mounted) router.go('/room/${widget.roomId}/watch/${widget.matchId}');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(friendlyRoomError(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    setState(() => _busy = true);
    try {
      final ok = await ref
          .read(tournamentRepositoryProvider)
          .verifyMatch(widget.matchId);
      if (mounted) setState(() => _verified = ok);
    } catch (_) {
      if (mounted) setState(() => _verified = false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final matchesAsync = ref.watch(matchesStreamProvider(widget.roomId));
    final membersAsync = ref.watch(roomMembersStreamProvider(widget.roomId));
    final poolAsync = ref.watch(draftPoolProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/room/${widget.roomId}/tournament'),
        ),
        title: const Text('Match'),
      ),
      body: SafeArea(
        child: matchesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _Note(
            title: 'Could not load the match',
            body: friendlyRoomError(error),
          ),
          data: (matches) {
            GafferMatch? match;
            for (final m in matches) {
              if (m.id == widget.matchId) match = m;
            }
            if (match == null) {
              return const _Note(
                title: 'Match not found',
                body: 'This match does not exist in the tournament.',
              );
            }
            final names = {
              for (final m in (membersAsync.value ?? const <RoomMember>[]))
                m.userId: m.displayName,
            };
            final playersById = {
              for (final p in (poolAsync.value?.players ?? const <Player>[]))
                p.id: p,
            };
            String nameOf(String? id) =>
                id == null ? 'TBD' : (names[id] ?? 'Player');
            String playerName(String id) => playersById[id]?.name ?? 'Player';
            final result = match.result;

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                SectionCard(
                  highlight: match.isPlayed,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          TagPill(
                            match.isBye
                                ? 'Bye'
                                : match.isPlayed
                                ? 'Final result'
                                : 'Pending',
                            tone: match.isPending
                                ? TagTone.warning
                                : TagTone.lime,
                          ),
                          const Spacer(),
                          Text(
                            'Round ${match.round} · Match ${match.matchNumber}',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _TeamScore(
                              name: nameOf(match.team1UserId),
                              score: match.score1,
                              winner:
                                  match.winnerId == match.team1UserId &&
                                  match.team1UserId != null,
                              xg: result?.team1.xg,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              '–',
                              style: text.headlineMedium?.copyWith(
                                color: GafferColors.muted,
                              ),
                            ),
                          ),
                          Expanded(
                            child: _TeamScore(
                              name: nameOf(match.team2UserId),
                              score: match.score2,
                              winner:
                                  match.winnerId == match.team2UserId &&
                                  match.team2UserId != null,
                              xg: result?.team2.xg,
                            ),
                          ),
                        ],
                      ),
                      if (result != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          [
                            if (result.wentExtraTime) 'After extra time',
                            if (result.pens != null)
                              'Penalties ${result.pens!.team1}–${result.pens!.team2}',
                            'xG ${result.team1.xg.toStringAsFixed(2)} – ${result.team2.xg.toStringAsFixed(2)}',
                          ].join(' · '),
                          style: text.bodySmall?.copyWith(
                            color: GafferColors.steel,
                          ),
                        ),
                        if (result.motm != null) ...[
                          const SizedBox(height: 8),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.star,
                                size: 15,
                                color: GafferColors.lime,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'MOTM: ${playerName(result.motm!)}',
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodySmall?.copyWith(
                                    color: GafferColors.lime,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                      if (match.isBye) ...[
                        const SizedBox(height: 14),
                        Text(
                          '${nameOf(match.winnerId)} advances automatically (bye).',
                          style: text.bodyMedium,
                        ),
                      ],
                      if (match.isPending) ...[
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => unawaited(_startLive()),
                          icon: const Icon(Icons.play_arrow, size: 19),
                          label: const Text('Kick off live'),
                        ),
                      ] else if (match.isLive) ...[
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: () => context.go(
                            '/room/${widget.roomId}/watch/${match!.id}',
                          ),
                          icon: const Icon(Icons.live_tv_outlined, size: 19),
                          label: Text("Watch live · ${match.clockMinute}'"),
                        ),
                      ],
                      if (match.isPlayed &&
                          result?.engineVersion == '1.0.0') ...[
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => unawaited(_verify()),
                          icon: const Icon(Icons.verified_outlined, size: 17),
                          label: Text(
                            _verified == null
                                ? 'Verify result integrity'
                                : _verified!
                                ? 'Verified — hash matches ✓'
                                : 'Verification FAILED',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (result != null) ...[
                  const SizedBox(height: 24),
                  Text('Timeline', style: text.titleMedium),
                  const SizedBox(height: 12),
                  SectionCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (var i = 0; i < result.events.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _EventRow(
                            event: result.events[i],
                            playerName: playerName(result.events[i].playerId),
                            assistName: result.events[i].assistId == null
                                ? null
                                : playerName(result.events[i].assistId!),
                            teamName: nameOf(result.events[i].teamUserId),
                          ),
                        ],
                        if (result.events.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('No events recorded.'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Player ratings', style: text.titleMedium),
                  const SizedBox(height: 12),
                  _RatingsCard(
                    title: nameOf(match.team1UserId),
                    playerIds: result.team1PlayerIds.toSet(),
                    ratings: result.ratings,
                    playersById: playersById,
                    motmId: result.motm,
                  ),
                  const SizedBox(height: 12),
                  _RatingsCard(
                    title: nameOf(match.team2UserId),
                    playerIds: result.team2PlayerIds.toSet(),
                    ratings: result.ratings,
                    playersById: playersById,
                    motmId: result.motm,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TeamScore extends StatelessWidget {
  const _TeamScore({
    required this.name,
    required this.score,
    required this.winner,
    this.xg,
  });

  final String name;
  final int? score;
  final bool winner;
  final double? xg;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Text(
          name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: winner ? GafferColors.lime : GafferColors.ink,
            fontSize: 15,
            fontWeight: winner ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          score?.toString() ?? '–',
          style: TextStyle(
            color: winner ? GafferColors.lime : GafferColors.ink,
            fontSize: 44,
            fontWeight: FontWeight.w900,
            height: 1,
          ),
        ),
        if (xg != null) ...[
          const SizedBox(height: 6),
          Text('xG ${xg!.toStringAsFixed(2)}', style: text.bodySmall),
        ],
      ],
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({
    required this.event,
    required this.playerName,
    required this.teamName,
    this.assistName,
  });

  final MatchEvent event;
  final String playerName;
  final String teamName;
  final String? assistName;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (icon, color, label) = switch (event.type) {
      'goal' => (
        Icons.sports_soccer,
        GafferColors.lime,
        assistName == null
            ? 'GOAL — $playerName'
            : 'GOAL — $playerName (assist $assistName)',
      ),
      'save' => (
        Icons.shield_outlined,
        GafferColors.steel,
        'Saved — $playerName',
      ),
      'yellow_card' => (
        Icons.stop,
        GafferColors.warning,
        'Yellow card — $playerName',
      ),
      'red_card' => (Icons.stop, GafferColors.danger, 'RED CARD — $playerName'),
      'pen_scored' => (
        Icons.sports_soccer,
        GafferColors.lime,
        'Penalty scored — $playerName',
      ),
      'pen_missed' => (
        Icons.circle_outlined,
        GafferColors.muted,
        'Penalty missed — $playerName',
      ),
      _ => (Icons.circle_outlined, GafferColors.muted, 'Miss — $playerName'),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Row(
        children: [
          SizedBox(
            width: 42,
            child: Text(
              "${event.minute}'",
              style: const TextStyle(
                color: GafferColors.muted,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ),
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(
                color: event.isGoal ? GafferColors.ink : GafferColors.muted,
                fontWeight: event.isGoal ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(teamName, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _RatingsCard extends StatelessWidget {
  const _RatingsCard({
    required this.title,
    required this.playerIds,
    required this.ratings,
    required this.playersById,
    this.motmId,
  });

  final String title;
  final Set<String> playerIds;
  final Map<String, double> ratings;
  final Map<String, Player> playersById;
  final String? motmId;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final entries =
        ratings.entries
            .where((e) => playerIds.isEmpty || playerIds.contains(e.key))
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));

    return SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(title, style: text.titleSmall),
          ),
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      playersById[entries[i].key]?.name ?? 'Player',
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: GafferColors.ink),
                    ),
                  ),
                  if (entries[i].key == motmId) ...[
                    const Icon(Icons.star, size: 14, color: GafferColors.lime),
                    const SizedBox(width: 8),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: GafferColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      entries[i].value.toStringAsFixed(1),
                      style: TextStyle(
                        color: entries[i].value >= 7.5
                            ? GafferColors.lime
                            : GafferColors.steel,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SectionCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleLarge),
                const SizedBox(height: 8),
                Text(body, style: text.bodyMedium),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
