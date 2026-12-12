import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/club_badge.dart';
import '../../app/widgets/player_card.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tactical_pitch.dart';
import '../../app/widgets/tag_pill.dart';
import '../../data/models/player.dart';
import '../../data/models/room.dart';
import '../../data/repositories/draft_repository.dart';
import '../../data/repositories/room_repository.dart';
import '../squad/chemistry.dart';
import '../squad/formation.dart';
import '../squad/manager_chip.dart';
import '../squad/managers.dart';
import 'draft_logic.dart';

class DraftScreen extends ConsumerStatefulWidget {
  const DraftScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<DraftScreen> createState() => _DraftScreenState();
}

class _DraftScreenState extends ConsumerState<DraftScreen> {
  Timer? _ticker;
  Timer? _cycleTimer;
  DateTime _now = DateTime.now();

  bool _busy = false;
  bool _spinning = false;
  String? _cycleClubId;
  String? _selectedSlotId;
  String? _spunSlotId;
  String? _selectedPlayerId;

  int _seenPick = -1;
  int _autoForPick = -1;

  /// Server-minus-local clock offset, re-estimated at every turn change
  /// from `turn_started_at`. Without this, a skewed device clock makes
  /// the countdown appear not to reset (e.g. stuck near 24s).
  Duration _clockSkew = Duration.zero;
  final _random = Random();

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _cycleTimer?.cancel();
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<Club> _candidateClubs(
    List<Club> clubs,
    List<Player> players,
    String position,
    Set<String> pickedIds, {
    String? excludeId,
  }) {
    return clubs.where((club) {
      if (club.id == excludeId) return false;
      return players.any(
        (p) =>
            p.clubId == club.id &&
            p.canPlay(position) &&
            !pickedIds.contains(p.id),
      );
    }).toList();
  }

  Future<void> _runSpinAnimation({
    required Future<Room> Function() call,
    required List<String> candidateIds,
  }) async {
    if (candidateIds.isEmpty) {
      _snack('No club has an available player for this slot.');
      return;
    }
    final stopwatch = Stopwatch()..start();
    setState(() {
      _busy = true;
      _spinning = true;
      _cycleClubId = candidateIds.first;
    });
    _cycleTimer?.cancel();
    _cycleTimer = Timer.periodic(const Duration(milliseconds: 110), (_) {
      if (!mounted) return;
      setState(
        () => _cycleClubId = candidateIds[_random.nextInt(candidateIds.length)],
      );
    });

    try {
      final room = await call();
      final elapsed = stopwatch.elapsedMilliseconds;
      const targetMs = 3400;
      if (elapsed < targetMs) {
        await Future<void>.delayed(Duration(milliseconds: targetMs - elapsed));
      }
      _cycleTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _spinning = false;
        _busy = false;
        _cycleClubId = room.spunClubId;
        _selectedPlayerId = null;
      });
    } catch (error) {
      _cycleTimer?.cancel();
      if (mounted) {
        setState(() {
          _spinning = false;
          _busy = false;
        });
      }
      _snack(friendlyRoomError(error));
    }
  }

  Future<void> _confirmPick(Room room, Player player, String slotId) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(draftRepositoryProvider)
          .makePick(roomId: room.id, playerId: player.id, slotId: slotId);
      if (!mounted) return;
      setState(() {
        _selectedPlayerId = null;
        _selectedSlotId = null;
        _spunSlotId = null;
        _busy = false;
      });
    } catch (error) {
      if (mounted) setState(() => _busy = false);
      _snack(friendlyRoomError(error));
    }
  }

  Future<void> _callAuto(String roomId, int pickNumber) async {
    try {
      await ref.read(draftRepositoryProvider).autoPick(roomId);
    } catch (error) {
      // turn_not_expired happens when this device's clock runs ahead of
      // the server's. Re-arm so the next frame retries instead of
      // stalling the turn until someone else resolves it.
      if (mounted && error.toString().contains('turn_not_expired')) {
        await Future<void>.delayed(const Duration(seconds: 4));
        if (mounted) setState(() => _autoForPick = -1);
        return;
      }
      // Other errors (already resolved by another client) are expected.
    }
    if (mounted) setState(() => _now = DateTime.now());
    assert(pickNumber >= 0);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final repo = ref.watch(draftRepositoryProvider);
    final myId = repo.currentUserId;

    final roomAsync = ref.watch(roomStreamProvider(widget.roomId));
    final membersAsync = ref.watch(roomMembersStreamProvider(widget.roomId));
    final picksAsync = ref.watch(picksStreamProvider(widget.roomId));
    final poolAsync = ref.watch(draftPoolProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/room/${widget.roomId}'),
        ),
        title: const Text('Draft'),
      ),
      body: SafeArea(
        child: roomAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _CenterNote(
            title: 'Could not load the draft',
            body: friendlyRoomError(error),
          ),
          data: (room) {
            if (room == null) {
              return _CenterNote(
                title: 'Room not found',
                body: 'This draft room does not exist or you are not a member.',
                actionLabel: 'Back to play',
                onAction: () => context.go('/play'),
              );
            }
            return _buildDraft(
              context,
              text,
              room,
              myId,
              membersAsync.value ?? const <RoomMember>[],
              picksAsync.value ?? const <DraftPick>[],
              poolAsync,
            );
          },
        ),
      ),
    );
  }

  Widget _buildDraft(
    BuildContext context,
    TextTheme text,
    Room room,
    String? myId,
    List<RoomMember> members,
    List<DraftPick> picks,
    AsyncValue<dynamic> poolAsync,
  ) {
    final pool = poolAsync.value;
    // Reset one-shot UI state when the turn advances, and re-sync the
    // countdown to the server's turn-start time for THIS pick.
    if (_seenPick != room.pickNumber) {
      _seenPick = room.pickNumber;
      final started = room.turnStartedAt;
      if (started != null) {
        _clockSkew = started.difference(_now);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _selectedSlotId = null;
          _spunSlotId = null;
          _selectedPlayerId = null;
          _spinning = false;
          _cycleClubId = null;
        });
      });
    }

    if (room.status == RoomStatus.lobby) {
      return _CenterNote(
        title: 'Draft has not started',
        body:
            'The host starts the draft from the lobby once everyone is ready.',
        actionLabel: 'Open lobby',
        onAction: () => context.go('/room/${room.id}'),
      );
    }

    final order = room.draftOrder;
    final playerCount = order.isEmpty ? members.length : order.length;
    final totalPicks =
        playerCount * (room.rosterSize > 0 ? room.rosterSize : 11);
    final ownerId = ownerForPick(order, room.pickNumber);
    final isMyTurn = ownerId == myId && room.status == RoomStatus.drafting;
    final ownerName = _nameFor(ownerId, members);
    final round = pickRound(room.pickNumber, playerCount);
    final reversed = isSnakeReversedRound(room.pickNumber, playerCount);

    final deadline = room.turnDeadline;
    final serverNow = _now.add(_clockSkew);
    final remaining = deadline?.difference(serverNow);
    final secondsLeft = remaining?.inSeconds ?? -1;
    final expired = deadline != null && secondsLeft <= 0;

    if (expired &&
        room.status == RoomStatus.drafting &&
        _autoForPick != room.pickNumber) {
      _autoForPick = room.pickNumber;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_callAuto(room.id, room.pickNumber));
      });
    }

    final pickedIds = picks.map((p) => p.playerId).toSet();
    final formation = Formation.byId(room.formationId);
    final focusUserId = room.status == RoomStatus.drafting
        ? (isMyTurn ? myId : ownerId)
        : myId;

    // Live chemistry for whoever's pitch is in focus.
    final focusXi = pool == null
        ? <String, Player>{}
        : {
            for (final e in _playersBySlot(focusUserId, picks, pool).entries)
              if (e.value != null) e.key: e.value!,
          };
    final focusMember = members
        .where((m) => m.userId == focusUserId)
        .firstOrNull;
    final focusManager = managerById(focusMember?.managerId);
    final focusClubsById = pool == null
        ? <String, Club>{}
        : {for (final c in (pool.clubs as List<Club>)) c.id: c};
    final focusChem = pool == null
        ? null
        : evaluateChemistry(
            formation: formation,
            xiBySlot: focusXi,
            clubsById: focusClubsById,
            manager: focusManager,
          );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        // ---- Turn header -------------------------------------------------
        SectionCard(
          highlight: isMyTurn,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TagPill(
                    room.status == RoomStatus.drafting
                        ? (isMyTurn ? 'Your pick' : "$ownerName's pick")
                        : 'Draft complete',
                    tone: isMyTurn ? TagTone.lime : TagTone.neutral,
                  ),
                  const Spacer(),
                  if (reversed && room.status == RoomStatus.drafting)
                    const TagPill('Snake · reversed', tone: TagTone.warning),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Round $round', style: text.titleLarge),
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      'Pick ${room.pickNumber + 1} of $totalPicks',
                      style: text.bodySmall,
                    ),
                  ),
                  const Spacer(),
                  if (room.status == RoomStatus.drafting)
                    Text(
                      expired ? 'AUTO-PICK…' : '${secondsLeft}s',
                      style: TextStyle(
                        color: secondsLeft <= 10 && secondsLeft >= 0
                            ? GafferColors.danger
                            : GafferColors.lime,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'monospace',
                      ),
                    ),
                ],
              ),
              if (room.status == RoomStatus.drafting) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: deadline == null
                        ? 0
                        : (secondsLeft.clamp(0, 45) / 45),
                    minHeight: 5,
                    backgroundColor: GafferColors.surfaceHigh,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      secondsLeft <= 10
                          ? GafferColors.danger
                          : GafferColors.lime,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _OrderStrip(
                order: order,
                members: members,
                currentOwnerId: ownerId,
                myId: myId,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        if (poolAsync.isLoading && pool == null)
          const Center(child: CircularProgressIndicator())
        else if (pool != null) ...[
          // ---- Pitch -----------------------------------------------------
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  TacticalPitch(
                    formation: formation,
                    height: 440,
                    playersBySlot: _playersBySlot(focusUserId, picks, pool),
                    links: focusChem == null
                        ? const []
                        : pitchLinksFor(focusChem),
                    chemBySlot: focusChem == null
                        ? const {}
                        : {for (final p in focusChem.players) p.slotId: p.chem},
                  ),
                  if (focusManager != null)
                    Positioned(
                      top: -14,
                      right: 10,
                      child: ManagerChip(
                        manager: focusManager,
                        club: focusClubsById[focusManager.mainClubId],
                        bonus: focusChem?.managerBonus,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          if (room.status == RoomStatus.manager) ...[
            SectionCard(
              highlight: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Draft complete — manager phase',
                    style: text.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'All $totalPicks picks are in. Choose your starting XI '
                    'from your 15 and lock it in. Chemistry counts only '
                    'the 11 on the pitch.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => context.go('/room/${room.id}/manager'),
                    icon: const Icon(Icons.groups_outlined, size: 19),
                    label: const Text('Pick your starting XI'),
                  ),
                ],
              ),
            ),
          ] else if (room.status == RoomStatus.xiReady) ...[
            SectionCard(
              highlight: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Every XI is locked', style: text.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    'All $totalPicks picks are in. The tournament bracket '
                    'and server-side simulation arrive in Session 5.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => context.go('/room/${room.id}'),
                    child: const Text('Back to lobby'),
                  ),
                ],
              ),
            ),
          ] else if (isMyTurn) ...[
            _buildMyTurn(
              context,
              text,
              room,
              formation,
              pool,
              picks,
              pickedIds,
            ),
          ] else ...[
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Waiting for $ownerName", style: text.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    room.spunClubId == null
                        ? 'Choosing a slot…'
                        : 'They spun '
                              '${_clubName(room.spunClubId, pool)} and are choosing a player.',
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
          ],

          // ---- Recent picks ---------------------------------------------
          if (picks.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Recent picks', style: text.titleMedium),
            const SizedBox(height: 10),
            SectionCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final pick in picks.reversed.take(6)) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Text(
                            '#${pick.pickNumber + 1}',
                            style: const TextStyle(
                              color: GafferColors.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${_playerName(pick.playerId, pool)} · ${_clubName(pick.clubSpun, pool)}',
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: GafferColors.ink,
                              ),
                            ),
                          ),
                          Text(
                            '${_nameFor(pick.userId, members)} · ${pick.slotId}',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (pick != picks.reversed.take(6).last)
                      const Divider(height: 1),
                  ],
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildMyTurn(
    BuildContext context,
    TextTheme text,
    Room room,
    Formation formation,
    dynamic pool,
    List<DraftPick> picks,
    Set<String> pickedIds,
  ) {
    final myId = ref.read(draftRepositoryProvider).currentUserId;
    final myPicks = picks.where((p) => p.userId == myId).toList();
    final filledSlots = myPicks.map((p) => p.slotId).toSet();
    final openSlots = formation.slots
        .where((s) => !filledSlots.contains(s.id))
        .toList();
    final myBenchPicks = myPicks
        .where((p) => p.slotId.startsWith('BENCH'))
        .toList();
    final benchNeeded = room.rosterSize - 11;
    final inBenchPhase =
        openSlots.isEmpty &&
        benchNeeded > 0 &&
        myBenchPicks.length < benchNeeded;

    final spunClubId = _spinning ? _cycleClubId : room.spunClubId;
    final spunClub = spunClubId == null ? null : pool.clubById(spunClubId);
    final activeSlotId = _spunSlotId ?? _selectedSlotId;
    FormationSlot? activeSlot = formation.slots
        .where((s) => s.id == activeSlotId)
        .firstOrNull;
    if (activeSlot == null && activeSlotId != null) {
      if (activeSlotId.startsWith('BENCH')) {
        activeSlot = FormationSlot(
          activeSlotId,
          activeSlotId.split('-').last,
          0,
          0,
        );
      } else if (activeSlotId.startsWith('POS:')) {
        activeSlot = FormationSlot(
          activeSlotId,
          activeSlotId.substring(4),
          0,
          0,
        );
      }
    }

    if (!inBenchPhase && !openSlots.isNotEmpty && room.spunClubId == null) {
      return const SizedBox.shrink();
    }
    final active = activeSlot;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (myBenchPicks.isNotEmpty) ...[
          SectionCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bench (${myBenchPicks.length}/$benchNeeded)',
                  style: text.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final bp in myBenchPicks)
                      _SlotChip(
                        label: _playerName(bp.playerId, pool),
                        selected: false,
                        onTap: () {},
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (room.spunClubId == null && !_spinning) ...[
          Text(
            inBenchPhase
                ? 'Bench pick · Choose a position'
                : '1 · Choose a slot',
            style: text.titleMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (inBenchPhase)
                for (final pos in const [
                  'GK',
                  'LB',
                  'CB',
                  'RB',
                  'CDM',
                  'CM',
                  'LW',
                  'ST',
                  'RW',
                ])
                  _SlotChip(
                    label: pos,
                    selected: _selectedSlotId == 'POS:$pos',
                    onTap: () => setState(() => _selectedSlotId = 'POS:$pos'),
                  )
              else
                for (final slot in openSlots)
                  _SlotChip(
                    label: '${slot.position} · ${slot.id}',
                    selected: _selectedSlotId == slot.id,
                    onTap: () => setState(() => _selectedSlotId = slot.id),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy || _selectedSlotId == null || active == null
                  ? null
                  : () {
                      final slot = active;
                      final spinSlotId = inBenchPhase
                          ? 'BENCH${myBenchPicks.length + 1}-${slot.position}'
                          : slot.id;
                      setState(() => _spunSlotId = spinSlotId);
                      final candidates = _candidateClubs(
                        pool.clubs,
                        pool.players,
                        slot.position,
                        pickedIds,
                      );
                      unawaited(
                        _runSpinAnimation(
                          call: () => ref
                              .read(draftRepositoryProvider)
                              .startTurn(room.id, spinSlotId),
                          candidateIds: candidates.map((c) => c.id).toList(),
                        ),
                      );
                    },
              icon: const Icon(Icons.casino_outlined, size: 19),
              label: Text(
                _selectedSlotId == null
                    ? (inBenchPhase
                          ? 'Pick a bench position'
                          : 'Pick a slot to spin')
                    : 'Spin the club wheel',
              ),
            ),
          ),
        ] else ...[
          Text('2 · Club landed', style: text.titleMedium),
          const SizedBox(height: 12),
          SectionCard(
            highlight: !_spinning,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: TagPill(
                    _spinning ? 'Spinning' : 'Club landed',
                    tone: _spinning ? TagTone.neutral : TagTone.lime,
                  ),
                ),
                const SizedBox(height: 18),
                if (spunClub != null)
                  Center(child: ClubBadge(club: spunClub, size: 44))
                else
                  const Center(
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                const SizedBox(height: 14),
                // The club name is the moment — full size, full name.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    spunClub?.name ?? 'Spinning…',
                    maxLines: 1,
                    style: TextStyle(
                      color: _spinning ? GafferColors.steel : GafferColors.ink,
                      fontSize: 52,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                      height: 1.05,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  active == null ? '' : 'For your ${active.position} slot',
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
                if (!_spinning && room.rerollsUsed < 1) ...[
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: _busy || active == null
                        ? null
                        : () {
                            final slotNow = active;
                            final candidates = _candidateClubs(
                              pool.clubs,
                              pool.players,
                              slotNow.position,
                              pickedIds,
                              excludeId: room.spunClubId,
                            );
                            unawaited(
                              _runSpinAnimation(
                                call: () => ref
                                    .read(draftRepositoryProvider)
                                    .rerollClub(room.id),
                                candidateIds: candidates
                                    .map((c) => c.id)
                                    .toList(),
                              ),
                            );
                          },
                    child: const Text('Reroll club ×1'),
                  ),
                ],
              ],
            ),
          ),
          if (!_spinning && spunClub != null && active != null) ...[
            const SizedBox(height: 20),
            Text('3 · Choose your player', style: text.titleMedium),
            const SizedBox(height: 12),
            _PlayerPanel(
              pool: pool,
              clubId: spunClub.id,
              position: active.position,
              pickedIds: pickedIds,
              selectedPlayerId: _selectedPlayerId,
              onSelect: (id) => setState(() => _selectedPlayerId = id),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy || _selectedPlayerId == null
                    ? null
                    : () {
                        final player = pool.players.firstWhere(
                          (p) => p.id == _selectedPlayerId,
                        );
                        unawaited(_confirmPick(room, player, active.id));
                      },
                child: Text(
                  _selectedPlayerId == null
                      ? 'Select a player'
                      : 'Draft ${_playerName(_selectedPlayerId!, pool)}',
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Map<String, Player?> _playersBySlot(
    String? userId,
    List<DraftPick> picks,
    dynamic pool,
  ) {
    final byId = {for (final p in (pool.players as List<Player>)) p.id: p};
    final result = <String, Player?>{};
    if (userId == null) return result;
    for (final pick in picks) {
      if (pick.userId != userId) continue;
      result[pick.slotId] = byId[pick.playerId];
    }
    return result;
  }

  String _nameFor(String? userId, List<RoomMember> members) {
    if (userId == null) return '—';
    for (final member in members) {
      if (member.userId == userId) return member.displayName;
    }
    return 'Player';
  }

  String _clubName(String? clubId, dynamic pool) {
    if (clubId == null) return '—';
    return pool.clubById(clubId)?.name ?? clubId;
  }

  String _playerName(String playerId, dynamic pool) {
    for (final player in (pool.players as List<Player>)) {
      if (player.id == playerId) return player.name;
    }
    return playerId;
  }
}

class _OrderStrip extends StatelessWidget {
  const _OrderStrip({
    required this.order,
    required this.members,
    required this.currentOwnerId,
    required this.myId,
  });

  final List<String> order;
  final List<RoomMember> members;
  final String? currentOwnerId;
  final String? myId;

  String _name(String id) {
    for (final m in members) {
      if (m.userId == id) return m.displayName;
    }
    return 'Player';
  }

  @override
  Widget build(BuildContext context) {
    if (order.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < order.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: order[i] == currentOwnerId
                    ? GafferColors.lime
                    : GafferColors.surfaceHigh,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${i + 1} · ${_name(order[i])}${order[i] == myId ? ' (you)' : ''}',
                style: TextStyle(
                  color: order[i] == currentOwnerId
                      ? const Color(0xFF101311)
                      : GafferColors.steel,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? GafferColors.lime : GafferColors.surfaceHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? GafferColors.lime : GafferColors.outline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF101311) : GafferColors.ink,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _PlayerPanel extends StatelessWidget {
  const _PlayerPanel({
    required this.pool,
    required this.clubId,
    required this.position,
    required this.pickedIds,
    required this.selectedPlayerId,
    required this.onSelect,
  });

  final dynamic pool;
  final String clubId;
  final String position;
  final Set<String> pickedIds;
  final String? selectedPlayerId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final players =
        (pool.playersOfClub(clubId) as List<Player>)
            .where((p) => p.canPlay(position) && !pickedIds.contains(p.id))
            .toList()
          ..sort((a, b) => b.overall.compareTo(a.overall));

    if (players.isEmpty) {
      return const SectionCard(
        child: Text('No available players at this club for that slot.'),
      );
    }

    return Column(
      children: [
        for (var i = 0; i < players.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          PlayerCard(
            player: players[i],
            club: pool.clubById(clubId),
            compact: true,
            selected: players[i].id == selectedPlayerId,
            onTap: () => onSelect(players[i].id),
          ),
        ],
      ],
    );
  }
}

class _CenterNote extends StatelessWidget {
  const _CenterNote({
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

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
                if (actionLabel != null) ...[
                  const SizedBox(height: 20),
                  FilledButton(onPressed: onAction, child: Text(actionLabel!)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
