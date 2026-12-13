import 'dart:async';
import 'dart:math' as math;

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
import '../squad/formation.dart';
import 'live_pitch.dart';
import 'movement.dart';

/// Live match viewer. The server advances one game-minute per real
/// second; this screen renders that minute's possession as a short
/// ball animation (pass chain -> shot -> outcome).
class MatchWatchScreen extends ConsumerStatefulWidget {
  const MatchWatchScreen({
    super.key,
    required this.roomId,
    required this.matchId,
  });

  final String roomId;
  final String matchId;

  @override
  ConsumerState<MatchWatchScreen> createState() => _MatchWatchScreenState();
}

class _MatchWatchScreenState extends ConsumerState<MatchWatchScreen> {
  Timer? _ticker;
  DateTime _now = DateTime.now();
  GafferMatch? _latestMatch;

  int _animMinute = -1;
  DateTime? _animStartReal;
  bool _advancing = false;
  DateTime? _lastAdvanceAttempt;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      unawaited(_maybeAdvance());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _maybeAdvance() async {
    final match = _latestMatch;
    if (match == null || !match.isLive || match.startedAt == null) return;
    if (_advancing) return;
    final last = _lastAdvanceAttempt;
    if (last != null && _now.difference(last).inMilliseconds < 850) return;

    final elapsedSeconds = _now.difference(match.startedAt!).inSeconds;
    if (elapsedSeconds <= match.clockMinute) return;

    _advancing = true;
    _lastAdvanceAttempt = _now;
    try {
      await ref.read(tournamentRepositoryProvider).advanceLive(match.id);
    } catch (_) {
      // too_early (device clock ahead of server) or already advanced
      // by another viewer — the stream will reflect the true minute.
    } finally {
      _advancing = false;
    }
  }

  Future<void> _startLive() async {
    try {
      await ref.read(tournamentRepositoryProvider).startLive(widget.matchId);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(friendlyRoomError(e))));
      }
    }
  }

  String _clockLabel(int minute, GafferMatch match) {
    if (match.isPlayed) return 'FT';
    if (minute > 120) return 'PENS';
    if (minute > 90) return 'ET ${minute - 90}′';
    return "$minute'";
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final matchesAsync = ref.watch(matchesStreamProvider(widget.roomId));
    final membersAsync = ref.watch(roomMembersStreamProvider(widget.roomId));
    final picksAsync = ref.watch(picksStreamProvider(widget.roomId));
    final eventsAsync = ref.watch(matchEventsStreamProvider(widget.matchId));
    final poolAsync = ref.watch(draftPoolProvider);
    final roomAsync = ref.watch(roomStreamProvider(widget.roomId));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/room/${widget.roomId}/tournament'),
        ),
        title: const Text('Live match'),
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
            _latestMatch = match;

            // Animation restart when the server minute changes.
            if (_animMinute != match.clockMinute) {
              _animMinute = match.clockMinute;
              _animStartReal = _now;
            }

            final members = membersAsync.value ?? const <RoomMember>[];
            final names = {for (final m in members) m.userId: m.displayName};
            final playersById = {
              for (final p in (poolAsync.value?.players ?? const <Player>[]))
                p.id: p,
            };
            final events = eventsAsync.value ?? const <MatchEvent>[];
            final formation = Formation.byId(
              roomAsync.value?.formationId ?? '433',
            );

            // Player spots from locked XI (xi_selection) or drafted XI.
            final spots =
                <
                  String,
                  ({Pt pt, Player player, bool isTeam1, String slotPos})
                >{};
            void addTeam(String? userId, bool isTeam1) {
              if (userId == null) return;
              final member = members
                  .where((m) => m.userId == userId)
                  .firstOrNull;
              final xiMap = <String, String>{
                if (member?.xiSelection != null) ...member!.xiSelection!,
                if (member?.xiSelection == null)
                  for (final pick in (picksAsync.value ?? const <DraftPick>[]))
                    if (pick.userId == userId &&
                        formation.slotById(pick.slotId) != null)
                      pick.slotId: pick.playerId,
              };
              for (final e in xiMap.entries) {
                final slot = formation.slotById(e.key);
                final player = playersById[e.value];
                if (slot == null || player == null) continue;
                spots[e.value] = (
                  pt: landscapePos(slot, attackingRight: isTeam1),
                  player: player,
                  isTeam1: isTeam1,
                  slotPos: slot.position,
                );
              }
            }

            addTeam(match.team1UserId, true);
            addTeam(match.team2UserId, false);
            final style1 = styleForManagerId(
              members
                  .where((m) => m.userId == match!.team1UserId)
                  .firstOrNull
                  ?.managerId,
            );
            final style2 = styleForManagerId(
              members
                  .where((m) => m.userId == match!.team2UserId)
                  .firstOrNull
                  ?.managerId,
            );

            final clock = match.clockMinute;
            final animEvent = _eventForMinute(events, clock);
            final animProgress = _animProgress(animEvent);

            // Continuous idle possession so quiet minutes still look
            // alive: ball circulates through field players, alternating
            // team every 3 game-minutes.
            final orderedSpots = <bool, List<Pt>>{
              true: [
                for (final s in spots.values)
                  if (s.isTeam1 && s.player.position != 'GK') s.pt,
              ]..sort((a, b) => a.x.compareTo(b.x)),
              false: [
                for (final s in spots.values)
                  if (!s.isTeam1 && s.player.position != 'GK') s.pt,
              ]..sort((a, b) => b.x.compareTo(a.x)),
            };
            final minuteFraction = _animStartReal == null
                ? 0.0
                : (_now.difference(_animStartReal!).inMilliseconds / 1000)
                      .clamp(0.0, 1.0);
            final possessionIsTeam1 = (clock ~/ 3).isEven;
            final ball = animEvent != null && animProgress < 1
                ? _ballPosition(animEvent, animProgress, spots, match)
                : match.isLive
                ? idleBallPosition(
                    clock + minuteFraction,
                    orderedSpots[possessionIsTeam1] ?? const [],
                    seedKey:
                        '${match.id}:${possessionIsTeam1 ? match.team1UserId : match.team2UserId}',
                  )
                : const Pt(0.5, 0.5);
            final ticker = _latestTicker(events, clock);

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                // Score bug.
                SectionCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          names[match.team1UserId] ?? 'Team 1',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall,
                        ),
                      ),
                      Text(
                        '${match.score1 ?? 0} – ${match.score2 ?? 0}',
                        style: const TextStyle(
                          color: GafferColors.ink,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          fontFamily: 'monospace',
                        ),
                      ),
                      Expanded(
                        child: Text(
                          names[match.team2UserId] ?? 'Team 2',
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 10),
                      TagPill(
                        match.isLive
                            ? 'LIVE ${_clockLabel(clock, match)}'
                            : match.isPlayed
                            ? 'FT'
                            : 'Pending',
                        tone: match.isLive
                            ? TagTone.danger
                            : match.isPlayed
                            ? TagTone.lime
                            : TagTone.warning,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (match.isPending)
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Ready when you are', style: text.titleLarge),
                        const SizedBox(height: 8),
                        Text(
                          'Start the live simulation — one game-minute '
                          'every second, the same for every viewer.',
                          style: text.bodyMedium,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => unawaited(_startLive()),
                          icon: const Icon(Icons.play_arrow, size: 19),
                          label: const Text('Kick off live'),
                        ),
                      ],
                    ),
                  )
                else
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _LivePitch(
                        spots: spots,
                        ball: ball,
                        event: animEvent,
                        progress: animProgress,
                        now: _now,
                        match: match,
                        style1: style1,
                        style2: style2,
                      ),
                      if (animEvent != null &&
                          animEvent.isGoal &&
                          animProgress > 0.68)
                        Positioned.fill(
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'GOAL!',
                                  style: TextStyle(
                                    color: GafferColors.lime,
                                    fontSize: 56,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 2,
                                    shadows: const [
                                      Shadow(
                                        color: Colors.black,
                                        blurRadius: 18,
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  playersById[animEvent.playerId]?.name ?? '',
                                  style: const TextStyle(
                                    color: GafferColors.ink,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    shadows: [
                                      Shadow(
                                        color: Colors.black,
                                        blurRadius: 12,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 14),
                SectionCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.podcasts,
                        size: 16,
                        color: GafferColors.lime,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          ticker ??
                              (match.isLive
                                  ? 'Kick-off at the neutral venue…'
                                  : match.isPlayed
                                  ? 'Full time.'
                                  : 'Waiting for kick-off…'),
                          style: text.bodyMedium?.copyWith(
                            color: GafferColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (match.isPlayed) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () =>
                        context.go('/room/${widget.roomId}/match/${match!.id}'),
                    icon: const Icon(Icons.receipt_long_outlined, size: 18),
                    label: const Text('Full-time report & ratings'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  MatchEvent? _eventForMinute(List<MatchEvent> events, int minute) {
    MatchEvent? best;
    var bestScore = -1;
    for (final e in events) {
      if (e.minute != minute) continue;
      final score = switch (e.type) {
        'goal' => 4,
        'pen_scored' || 'pen_missed' => 4,
        'save' || 'miss' => 3,
        _ => 1,
      };
      if (score > bestScore) {
        bestScore = score;
        best = e;
      }
    }
    return best;
  }

  double _animProgress(MatchEvent? event) {
    final start = _animStartReal;
    if (event == null || start == null) return 1;
    final durationMs = event.isGoal || event.isPen ? 1500 : 1000;
    return (_now.difference(start).inMilliseconds / durationMs).clamp(0, 1);
  }

  Pt _ballPosition(
    MatchEvent? event,
    double progress,
    Map<String, ({Pt pt, Player player, bool isTeam1, String slotPos})> spots,
    GafferMatch match,
  ) {
    const centre = Pt(0.5, 0.5);
    if (event == null) return centre;
    final isTeam1 = event.teamUserId == match.team1UserId;
    final attackingRight = isTeam1;

    Pt target;
    if (event.isPen) {
      final rng = math.Random(fnv1a32('${match.id}:${event.minute}'));
      target = Pt(attackingRight ? 1.02 : -0.02, rng.nextBool() ? 0.34 : 0.66);
      final from = Pt(attackingRight ? 0.8 : 0.2, 0.5);
      return from.lerp(target, progress);
    }

    final chainPoints = <Pt>[
      for (final pid in event.chainIds)
        if (spots[pid] != null) spots[pid]!.pt,
      if (event.assistId != null && spots[event.assistId] != null)
        spots[event.assistId]!.pt,
    ];
    final shooterSpot = spots[event.playerId]?.pt ?? centre;
    Pt shotTarget;
    switch (event.type) {
      case 'goal':
        final rng = math.Random(fnv1a32('${match.id}:${event.minute}:goal'));
        shotTarget = Pt(
          attackingRight ? 1.03 : -0.03,
          0.5 + (rng.nextDouble() * 0.16 - 0.08),
        );
      case 'save':
        final gk = spots.values.firstWhere(
          (s) => s.isTeam1 != isTeam1 && s.player.position == 'GK',
          orElse: () => (
            pt: Pt(attackingRight ? 0.94 : 0.06, 0.5),
            player: spots.values.first.player,
            isTeam1: !isTeam1,
            slotPos: 'GK',
          ),
        );
        shotTarget = gk.pt;
      case 'miss':
        final rng = math.Random(fnv1a32('${match.id}:${event.minute}:miss'));
        shotTarget = Pt(
          attackingRight ? 1.0 : 0.0,
          0.5 + (rng.nextBool() ? 1 : -1) * (0.22 + rng.nextDouble() * 0.1),
        );
      default:
        return centre;
    }

    final points = [...chainPoints, shooterSpot];
    if (points.isEmpty) return centre;
    if (progress < 0.68) {
      final p = progress / 0.68;
      if (points.length == 1) return points.first;
      final scaled = p * (points.length - 1);
      final idx = scaled.floor().clamp(0, points.length - 2);
      return points[idx].lerp(points[idx + 1], scaled - idx);
    }
    final shotProgress = ((progress - 0.68) / 0.32).clamp(0.0, 1.0);
    return shooterSpot.lerp(shotTarget, shotProgress);
  }

  String? _latestTicker(List<MatchEvent> events, int clock) {
    MatchEvent? latest;
    for (final e in events) {
      if (e.minute <= clock) latest = e;
    }
    if (latest == null) return null;
    final name = latest.playerId;
    return switch (latest.type) {
      'goal' => "${latest.minute}' GOAL — $name scores!",
      'pen_scored' => 'Penalty scored — $name',
      'pen_missed' => 'Penalty missed — $name',
      'save' => "${latest.minute}' Saved — $name's effort is kept out",
      'miss' => "${latest.minute}' Miss — $name fires wide",
      'yellow_card' => "${latest.minute}' Yellow card — $name",
      'red_card' => "${latest.minute}' RED CARD — $name",
      _ => null,
    };
  }
}

class _LivePitch extends StatelessWidget {
  const _LivePitch({
    required this.spots,
    required this.ball,
    required this.event,
    required this.progress,
    required this.now,
    required this.match,
    this.style1 = ManagerStyle.balanced,
    this.style2 = ManagerStyle.balanced,
  });

  final Map<String, ({Pt pt, Player player, bool isTeam1, String slotPos})>
  spots;
  final Pt ball;
  final MatchEvent? event;
  final double progress;
  final DateTime now;
  final GafferMatch match;
  final ManagerStyle style1;
  final ManagerStyle style2;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = width * 0.64;
        return Container(
          height: height,
          decoration: BoxDecoration(
            color: const Color(0xFF122019),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: GafferColors.outline),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: CustomPaint(
              size: Size(width, height),
              painter: _LivePitchPainter(
                spots: [
                  for (final s in spots.values)
                    (
                      pt: _adjusted(s.pt, s.slotPos, s.player, s.isTeam1, ball),
                      player: s.player,
                      isTeam1: s.isTeam1,
                      isShooter: event?.playerId == s.player.id,
                    ),
                ],
                ball: ball,
                goalFlash: event?.isGoal == true && progress > 0.68,
                nowMs: now.millisecondsSinceEpoch,
              ),
            ),
          ),
        );
      },
    );
  }

  Pt _adjusted(
    Pt base,
    String slotPos,
    Player player,
    bool isTeam1,
    Pt ballPos,
  ) {
    final e = event;
    // Penalty taker steps to the spot.
    if (e != null && e.isPen && e.playerId == player.id) {
      final attackingRight = e.teamUserId == match.team1UserId;
      return Pt(attackingRight ? 0.8 : 0.2, 0.5);
    }
    final teamId = isTeam1 ? match.team1UserId : match.team2UserId;
    final hasPossession = e != null && e.minute == match.clockMinute
        ? e.teamUserId == teamId
        : ((match.clockMinute ~/ 3).isEven == isTeam1);
    return playerPositionAt(
      base: base,
      slotPos: slotPos,
      player: player,
      ball: ballPos,
      nowMs: now.millisecondsSinceEpoch,
      isTeam1: isTeam1,
      hasPossession: hasPossession,
      style: isTeam1 ? style1 : style2,
    );
  }
}

class _LivePitchPainter extends CustomPainter {
  _LivePitchPainter({
    required this.spots,
    required this.ball,
    required this.goalFlash,
    required this.nowMs,
  });

  final List<({Pt pt, Player player, bool isTeam1, bool isShooter})> spots;
  final Pt ball;
  final bool goalFlash;
  final int nowMs;

  @override
  void paint(Canvas canvas, Size size) {
    // Mowing bands (vertical stripes for landscape pitch).
    final bandPaint = Paint()..color = Colors.white.withValues(alpha: 0.025);
    for (var i = 0; i < 12; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(size.width * i / 12, 0, size.width / 12, size.height),
        bandPaint,
      );
    }

    final line = Paint()
      ..color = GafferColors.steel.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final inset = 12.0;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    canvas.drawRect(rect, line);
    canvas.drawLine(
      Offset(size.width / 2, rect.top),
      Offset(size.width / 2, rect.bottom),
      line,
    );
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      size.height * 0.16,
      line,
    );

    // Penalty boxes + six-yard boxes, both ends.
    for (final leftSide in [true, false]) {
      final boxW = rect.width * 0.16;
      final boxH = rect.height * 0.56;
      final boxX = leftSide ? rect.left : rect.right - boxW;
      canvas.drawRect(
        Rect.fromLTWH(boxX, (size.height - boxH) / 2, boxW, boxH),
        line,
      );
      final smallW = rect.width * 0.06;
      final smallH = rect.height * 0.3;
      final smallX = leftSide ? rect.left : rect.right - smallW;
      canvas.drawRect(
        Rect.fromLTWH(smallX, (size.height - smallH) / 2, smallW, smallH),
        line,
      );
    }

    // Goals: white posts outside the line, centred.
    final goalPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 3;
    final goalHalf = rect.height * 0.09;
    final cy = size.height / 2;
    canvas.drawLine(
      Offset(rect.left - 5, cy - goalHalf),
      Offset(rect.left - 5, cy + goalHalf),
      goalPaint,
    );
    canvas.drawLine(
      Offset(rect.right + 5, cy - goalHalf),
      Offset(rect.right + 5, cy + goalHalf),
      goalPaint,
    );
    if (goalFlash) {
      final flash = Paint()
        ..color = GafferColors.lime.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3;
      final pulse = 1 + 0.15 * math.sin(nowMs / 90);
      canvas.drawCircle(
        Offset(size.width / 2, size.height / 2),
        size.height * 0.2 * pulse,
        flash,
      );
    }

    // Players.
    final radius = (size.height * 0.045).clamp(13.0, 22.0);
    for (final s in spots) {
      final centre = Offset(s.pt.x * size.width, s.pt.y * size.height);
      if (s.isShooter) {
        final ring = Paint()
          ..color = GafferColors.lime.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2;
        canvas.drawCircle(centre, radius + 3.5, ring);
      }
      final fill = Paint()
        ..color = s.isTeam1 ? GafferColors.lime : GafferColors.steel;
      canvas.drawCircle(centre, radius, fill);
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..color = GafferColors.background
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      final initials = s.player.name
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .take(2)
          .map((w) => w[0].toUpperCase())
          .join();
      final painter = TextPainter(
        text: TextSpan(
          text: initials,
          style: TextStyle(
            color: GafferColors.background,
            fontSize: radius * 0.72,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(centre.dx - painter.width / 2, centre.dy - painter.height / 2),
      );

      final surname = s.player.name.trim().split(RegExp(r'\s+')).last;
      final label = TextPainter(
        text: TextSpan(
          text: surname,
          style: const TextStyle(
            color: GafferColors.ink,
            fontSize: 9,
            fontWeight: FontWeight.w600,
            shadows: [Shadow(color: Colors.black, blurRadius: 5)],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: radius * 2.6);
      label.paint(
        canvas,
        Offset(centre.dx - label.width / 2, centre.dy + radius + 2),
      );
    }

    // Ball.
    final ballCentre = Offset(ball.x * size.width, ball.y * size.height);
    canvas.drawCircle(
      ballCentre + const Offset(1.5, 2),
      6.5,
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );
    canvas.drawCircle(ballCentre, 6.5, Paint()..color = Colors.white);
    canvas.drawCircle(
      ballCentre,
      6.5,
      Paint()
        ..color = GafferColors.background
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _LivePitchPainter old) => true;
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
