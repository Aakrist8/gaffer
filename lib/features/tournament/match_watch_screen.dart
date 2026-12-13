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
  int _bannerSetForMinute = -1;
  MatchEvent? _bannerEvent;
  DateTime? _bannerUntil;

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

    // Broadcast pace: 1 game-minute per 2 real seconds.
    final targetMinute = _now.difference(match.startedAt!).inSeconds ~/ 2;
    if (targetMinute <= match.clockMinute) return;

    _advancing = true;
    _lastAdvanceAttempt = _now;
    try {
      var current = match;
      var attempts = 0;
      while (current.clockMinute < targetMinute && attempts < 5) {
        current = await ref
            .read(tournamentRepositoryProvider)
            .advanceLive(match.id);
        attempts++;
      }
    } catch (_) {
      // too_early (device clock ahead of server) or already advanced
      // by another viewer â€” the stream will reflect the true minute.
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
    if (minute > 90) return 'ET ${minute - 90}â€²';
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

            // Set the event banner once per new minute.
            if (_bannerSetForMinute != clock) {
              _bannerSetForMinute = clock;
              final banner = _bannerSourceEvent(events, clock);
              _bannerEvent = banner;
              _bannerUntil = banner == null
                  ? null
                  : _now.add(Duration(milliseconds: _bannerDurationMs(banner)));
            }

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
            final goalMinutes = [
              for (final e in events)
                if (e.type == 'goal') e.minute,
            ];
            final isKickoff =
                match.isLive && isKickoffMinute(clock, goalMinutes);
            final kickBlend = !isKickoff
                ? 1.0
                : _smoothstep((minuteFraction / 0.45).clamp(0.0, 1.0));
            Pt idleBall() => idleBallPosition(
              clock + minuteFraction,
              orderedSpots[possessionIsTeam1] ?? const [],
              seedKey:
                  '${match!.id}:${possessionIsTeam1 ? match.team1UserId : match.team2UserId}',
            );
            final sinceAnimMs = _animStartReal == null
                ? 999999
                : _now.difference(_animStartReal!).inMilliseconds;
            Pt ball;
            if (animEvent != null && animProgress < 1) {
              ball = _ballPosition(animEvent, animProgress, spots, match);
            } else if (animEvent != null && sinceAnimMs < _holdMs(animEvent)) {
              // Ball stays in the net / with the keeper / wide while the
              // event banner plays â€” no teleport back to centre.
              ball = _ballPosition(animEvent, 1, spots, match);
            } else if (match.isLive) {
              var idlePt = idleBall();
              // Smooth turnover at the 3-minute possession boundary.
              final withinCycle = (clock + minuteFraction) % 3;
              if (withinCycle < 0.4 && clock >= 3) {
                final prevSpots = orderedSpots[!possessionIsTeam1] ?? const [];
                final prevPath = idleBallPath(
                  (clock ~/ 3) - 1,
                  prevSpots,
                  seedKey:
                      '${match.id}:${possessionIsTeam1 ? match.team2UserId : match.team1UserId}',
                );
                if (prevPath.isNotEmpty) {
                  final t = (withinCycle / 0.4).clamp(0.0, 1.0);
                  final s = t * t * (3 - 2 * t);
                  idlePt = prevPath.last.lerp(idlePt, s);
                }
              }
              // Restart blend after a shot: goal kickoff from centre,
              // keeper distribution after a save, goal-kick after a miss.
              final prevEvent = _eventForMinute(events, clock - 1);
              if (prevEvent != null &&
                  (prevEvent.type == 'goal' ||
                      prevEvent.type == 'save' ||
                      prevEvent.type == 'miss') &&
                  minuteFraction < 0.4) {
                final from = _ballPosition(prevEvent, 1, spots, match);
                final t = (minuteFraction / 0.4).clamp(0.0, 1.0);
                final s = t * t * (3 - 2 * t);
                idlePt = from.lerp(idlePt, s);
              }
              ball = idlePt;
            } else {
              ball = const Pt(0.5, 0.5);
            }
            // Kickoff: ball sits on the centre spot while players set
            // in their own halves, then play spreads out.
            if (isKickoff && minuteFraction < 0.25) {
              final t = (minuteFraction / 0.25).clamp(0.0, 1.0);
              ball = ball.lerp(const Pt(0.5, 0.5), 1 - t);
            }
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
                        '${match.score1 ?? 0} - ${match.score2 ?? 0}',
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
                          'Start the live simulation â€” one game-minute '
                          'every two seconds, the same for every viewer.',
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
                        playMinute: clock + minuteFraction,
                        kickBlend: kickBlend,
                      ),
                      if (_bannerEvent != null &&
                          _bannerUntil != null &&
                          _now.isBefore(_bannerUntil!))
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _bannerTitle(_bannerEvent!),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: _bannerColor(_bannerEvent!),
                                      fontSize: 48,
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
                                    playersById[_bannerEvent!.playerId]?.name ??
                                        '',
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
                                  ? 'Kick-off at the neutral venueâ€¦'
                                  : match.isPlayed
                                  ? 'Full time.'
                                  : 'Waiting for kick-offâ€¦'),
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
    final durationMs = switch (event.type) {
      'goal' || 'pen_scored' || 'pen_missed' => 2000,
      'save' || 'miss' => 1700,
      'yellow_card' || 'red_card' => 1300,
      _ => 1200,
    };
    return (_now.difference(start).inMilliseconds / durationMs).clamp(0, 1);
  }

  /// How long the ball stays at its outcome spot after the shot.
  int _holdMs(MatchEvent event) => switch (event.type) {
    'goal' || 'pen_scored' || 'pen_missed' => 2600,
    'save' || 'miss' => 2000,
    'red_card' => 2200,
    'yellow_card' => 1500,
    _ => 1200,
  };

  /// How long the big centre banner stays up for an event.
  int _bannerDurationMs(MatchEvent event) => switch (event.type) {
    'goal' => 2600,
    'red_card' => 2200,
    'pen_scored' || 'pen_missed' => 1800,
    'yellow_card' => 1200,
    _ => 0,
  };

  double _smoothstep(double t) {
    final c = t.clamp(0.0, 1.0);
    return c * c * (3 - 2 * c);
  }

  String _bannerTitle(MatchEvent e) => switch (e.type) {
    'goal' => 'GOAL!',
    'red_card' => 'RED CARD',
    'yellow_card' => 'YELLOW CARD',
    'pen_scored' => 'PENALTY SCORED!',
    'pen_missed' => 'PENALTY MISSED',
    _ => e.type.toUpperCase(),
  };

  Color _bannerColor(MatchEvent e) => switch (e.type) {
    'goal' || 'pen_scored' => GafferColors.lime,
    'red_card' => GafferColors.danger,
    'yellow_card' => GafferColors.warning,
    _ => GafferColors.steel,
  };

  MatchEvent? _bannerSourceEvent(List<MatchEvent> events, int minute) {
    MatchEvent? best;
    var bestScore = -1;
    for (final e in events) {
      if (e.minute != minute) continue;
      final score = switch (e.type) {
        'goal' => 4,
        'red_card' => 3,
        'pen_scored' || 'pen_missed' => 2,
        'yellow_card' => 1,
        _ => 0,
      };
      if (score > bestScore) {
        bestScore = score;
        best = e;
      }
    }
    return bestScore > 0 ? best : null;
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
      'goal' => "${latest.minute}' GOAL â€” $name scores!",
      'pen_scored' => 'Penalty scored â€” $name',
      'pen_missed' => 'Penalty missed â€” $name',
      'save' => "${latest.minute}' Saved â€” $name's effort is kept out",
      'miss' => "${latest.minute}' Miss â€” $name fires wide",
      'yellow_card' => "${latest.minute}' Yellow card â€” $name",
      'red_card' => "${latest.minute}' RED CARD â€” $name",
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
    required this.playMinute,
    this.kickBlend = 1.0,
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
  final double playMinute;
  final double kickBlend;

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
    final double blend;
    if (e != null && e.minute == match.clockMinute) {
      blend = e.teamUserId == teamId ? 1.0 : -1.0;
    } else {
      // Smooth possession settle: sine over 6-minute full cycle
      // (+1 team1 peak at 1.5', -1 team2 peak at 4.5').
      final s = math.sin(math.pi * playMinute / 3);
      blend = isTeam1 ? s : -s;
    }
    final normal = playerPositionAt(
      base: base,
      slotPos: slotPos,
      player: player,
      ball: ballPos,
      nowMs: now.millisecondsSinceEpoch,
      isTeam1: isTeam1,
      possessionBlend: blend,
      style: isTeam1 ? style1 : style2,
    );
    if (kickBlend >= 1) return normal;
    // Restart shape: everyone in his own half, gliding out as play resumes.
    return kickoffSpot(base, isTeam1).lerp(normal, kickBlend);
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
        ellipsis: '...',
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
