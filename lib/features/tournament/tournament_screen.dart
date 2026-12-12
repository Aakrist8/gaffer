import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';
import '../../data/models/match.dart';
import '../../data/models/room.dart';
import '../../data/repositories/room_repository.dart';
import '../../data/repositories/tournament_repository.dart';

class TournamentScreen extends ConsumerStatefulWidget {
  const TournamentScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<TournamentScreen> createState() => _TournamentScreenState();
}

class _TournamentScreenState extends ConsumerState<TournamentScreen> {
  bool _simulating = false;
  String? _simError;

  Future<void> _simulatePending(List<GafferMatch> matches) async {
    if (_simulating) return;
    _simulating = true;
    final repo = ref.read(tournamentRepositoryProvider);
    for (final match in matches) {
      if (!mounted) return;
      if (match.status != MatchStatus.pending) continue;
      try {
        await repo.simulateMatch(match.id);
        if (mounted && _simError != null) {
          setState(() => _simError = null);
        }
      } catch (error) {
        // Surface failures instead of spinning silently forever.
        if (mounted) {
          setState(() => _simError = error.toString());
        }
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    if (mounted) setState(() => _simulating = false);
  }

  String _roundLabel(int round, int maxRound) {
    if (round == maxRound) return 'Final';
    if (round == maxRound - 1 && maxRound > 1) return 'Semi-finals';
    if (round == maxRound - 2 && maxRound > 2) return 'Quarter-finals';
    return 'Round $round';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final roomAsync = ref.watch(roomStreamProvider(widget.roomId));
    final membersAsync = ref.watch(roomMembersStreamProvider(widget.roomId));
    final matchesAsync = ref.watch(matchesStreamProvider(widget.roomId));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/room/${widget.roomId}'),
        ),
        title: const Text('Tournament'),
        actions: [
          if (_simulating)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: roomAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _Note(
            title: 'Could not load the tournament',
            body: friendlyRoomError(error),
          ),
          data: (room) {
            if (room == null) {
              return const _Note(
                title: 'Room not found',
                body: 'This room does not exist or you are not a member.',
              );
            }
            final members = membersAsync.value ?? const <RoomMember>[];
            final names = {for (final m in members) m.userId: m.displayName};
            final matches = matchesAsync.value ?? const <GafferMatch>[];

            final pending = matches.where((m) => m.isPending).toList();
            if (pending.isNotEmpty && !_simulating && _simError == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                unawaited(_simulatePending(pending));
              });
            }

            final maxRound = matches.isEmpty
                ? 0
                : matches.map((m) => m.round).reduce((a, b) => a > b ? a : b);
            final rounds = <int>{for (final m in matches) m.round}.toList()
              ..sort();

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                if (room.status == RoomStatus.done && room.championId != null)
                  SectionCard(
                    highlight: true,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.emoji_events,
                          color: GafferColors.lime,
                          size: 34,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Champion', style: text.bodySmall),
                              Text(
                                names[room.championId] ?? 'Winner',
                                style: text.titleLarge,
                              ),
                            ],
                          ),
                        ),
                        const TagPill('Done', tone: TagTone.lime),
                      ],
                    ),
                  )
                else
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _simError != null
                                    ? 'Simulation failed — see below.'
                                    : _simulating
                                    ? 'Simulating matches on the server…'
                                    : 'Matches simulate once, server-side — '
                                          'everyone sees the same results.',
                                style: text.bodyMedium,
                              ),
                            ),
                            const TagPill('Live', tone: TagTone.lime),
                          ],
                        ),
                        if (_simError != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _simError!.length > 220
                                ? '${_simError!.substring(0, 220)}…'
                                : _simError!,
                            style: text.bodySmall?.copyWith(
                              color: GafferColors.danger,
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _simulating
                                ? null
                                : () {
                                    setState(() => _simError = null);
                                    unawaited(_simulatePending(pending));
                                  },
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Retry simulation'),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 20),
                if (matches.isEmpty)
                  Text(
                    'No matches yet. The host starts the tournament from '
                    'the manager phase once every XI is locked.',
                    style: text.bodyMedium,
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final round in rounds) ...[
                          if (round != rounds.first) const SizedBox(width: 18),
                          SizedBox(
                            width: 252,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _roundLabel(round, maxRound),
                                  style: text.titleMedium,
                                ),
                                const SizedBox(height: 12),
                                for (final match in matches.where(
                                  (m) => m.round == round,
                                )) ...[
                                  _MatchCard(
                                    match: match,
                                    names: names,
                                    onTap: match.isPlayed
                                        ? () => context.go(
                                            '/room/${widget.roomId}/match/${match.id}',
                                          )
                                        : null,
                                  ),
                                  const SizedBox(height: 12),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.match, required this.names, this.onTap});

  final GafferMatch match;
  final Map<String, String> names;
  final VoidCallback? onTap;

  String _name(String? id) => id == null ? 'TBD' : (names[id] ?? 'Player');

  Widget _row(String? userId, int? score, bool isWinner) {
    return Row(
      children: [
        Expanded(
          child: Text(
            _name(userId),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isWinner ? GafferColors.lime : GafferColors.ink,
              fontWeight: isWinner ? FontWeight.w800 : FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
        if (isWinner && match.isPlayed)
          const Icon(Icons.check, size: 15, color: GafferColors.lime),
        const SizedBox(width: 8),
        Text(
          score?.toString() ?? '–',
          style: TextStyle(
            color: isWinner ? GafferColors.lime : GafferColors.steel,
            fontSize: 17,
            fontWeight: FontWeight.w800,
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = match.result;
    return SectionCard(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      highlight: match.isPlayed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Match ${match.matchNumber}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: GafferColors.muted,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              TagPill(
                match.isBye
                    ? 'Bye'
                    : match.isPlayed
                    ? 'Played'
                    : 'Pending',
                tone: match.isPlayed || match.isBye
                    ? TagTone.lime
                    : TagTone.warning,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _row(
            match.team1UserId,
            match.score1,
            match.winnerId == match.team1UserId && match.team1UserId != null,
          ),
          const SizedBox(height: 8),
          _row(
            match.team2UserId,
            match.score2,
            match.winnerId == match.team2UserId && match.team2UserId != null,
          ),
          if (result?.pens != null) ...[
            const SizedBox(height: 10),
            Text(
              'Pens ${result!.pens!.team1}–${result.pens!.team2}'
              '${result.wentExtraTime ? ' · after extra time' : ''}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: GafferColors.steel),
            ),
          ] else if (result?.wentExtraTime ?? false) ...[
            const SizedBox(height: 10),
            Text(
              'After extra time',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: GafferColors.steel),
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
