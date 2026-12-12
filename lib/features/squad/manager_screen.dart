import 'dart:async';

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
import 'chemistry.dart';
import 'formation.dart';
import 'manager_logic.dart';
import 'manager_chip.dart';
import 'managers.dart';

/// Manager phase: choose the starting XI from the full drafted squad
/// (starters + bench), balancing rating vs chemistry, then lock it.
class ManagerScreen extends ConsumerStatefulWidget {
  const ManagerScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<ManagerScreen> createState() => _ManagerScreenState();
}

class _ManagerScreenState extends ConsumerState<ManagerScreen> {
  bool _initialized = false;
  bool _managerInit = false;
  Map<String, Player> _xi = const {};
  String? _selectedBenchId;
  String? _selectedStarterSlot;
  String? _managerId;
  bool _busy = false;

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save({required bool lock}) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(roomRepositoryProvider)
          .setXi(
            roomId: widget.roomId,
            xiBySlot: {for (final e in _xi.entries) e.key: e.value.id},
            lock: lock,
          );
      if (mounted) {
        _snack(lock ? 'Starting XI locked 🔒' : 'XI saved');
      }
    } catch (error) {
      if (mounted) _snack(friendlyRoomError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setManager(String? managerId) async {
    setState(() => _managerId = managerId);
    try {
      await ref
          .read(roomRepositoryProvider)
          .setManager(widget.roomId, managerId);
    } catch (error) {
      if (mounted) _snack('${friendlyRoomError(error)} (kept locally)');
    }
  }

  void _onSlotTap(FormationSlot slot, bool locked, Formation formation) {
    if (locked) {
      _snack('XI locked — unlock to make changes.');
      return;
    }
    final benchId = _selectedBenchId;
    if (benchId != null) {
      final player = _playerById(benchId);
      if (player == null) return;
      if (!player.canPlay(slot.position)) {
        _snack('${player.name} cannot play ${slot.position}.');
        return;
      }
      setState(() {
        _xi = {..._xi, slot.id: player};
        _selectedBenchId = null;
        _selectedStarterSlot = null;
      });
      return;
    }
    setState(() {
      _selectedStarterSlot = _selectedStarterSlot == slot.id ? null : slot.id;
    });
  }

  void _onBenchTap(Player player, bool locked) {
    if (locked) {
      _snack('XI locked — unlock to make changes.');
      return;
    }
    final slotId = _selectedStarterSlot;
    if (slotId != null) {
      final slot = Formation.byId(_formationIdForContext).slotById(slotId);
      if (slot != null && !player.canPlay(slot.position)) {
        _snack('${player.name} cannot play ${slot.position}.');
        return;
      }
      setState(() {
        _xi = {..._xi, slotId: player};
        _selectedStarterSlot = null;
        _selectedBenchId = null;
      });
      return;
    }
    setState(() {
      _selectedBenchId = _selectedBenchId == player.id ? null : player.id;
      _selectedStarterSlot = null;
    });
  }

  String _formationIdForContext = '433';
  final Map<String, Player> _rosterById = {};

  Player? _playerById(String id) => _rosterById[id];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final myId = ref.watch(roomRepositoryProvider).currentUserId;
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
        title: const Text('Manager phase'),
      ),
      body: SafeArea(
        child: roomAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _Note(
            title: 'Could not load the room',
            body: friendlyRoomError(error),
          ),
          data: (room) {
            if (room == null) {
              return const _Note(
                title: 'Room not found',
                body: 'This room does not exist or you are not a member.',
              );
            }
            final pool = poolAsync.value;
            if (pool == null) {
              return const Center(child: CircularProgressIndicator());
            }

            final members = membersAsync.value ?? const <RoomMember>[];
            final picks = picksAsync.value ?? const <DraftPick>[];
            final myMember = members.where((m) => m.userId == myId).firstOrNull;
            if (!_managerInit && myMember != null) {
              _managerInit = true;
              _managerId = myMember.managerId;
            }
            final manager = managerById(_managerId);
            final formation = Formation.byId(room.formationId);
            _formationIdForContext = formation.id;

            final playersById = {for (final p in pool.players) p.id: p};
            _rosterById
              ..clear()
              ..addEntries(
                picks
                    .where((p) => p.userId == myId)
                    .map((p) => playersById[p.playerId])
                    .whereType<Player>()
                    .map((p) => MapEntry(p.id, p)),
              );
            final roster = _rosterById.values.toList();
            final clubsById = {for (final c in pool.clubs) c.id: c};

            if (!_initialized && roster.isNotEmpty) {
              _initialized = true;
              final saved = myMember?.xiSelection;
              final seeded = <String, Player>{
                if (saved != null)
                  for (final e in saved.entries)
                    if (_rosterById[e.value] != null)
                      e.key: _rosterById[e.value]!,
                if (saved == null)
                  for (final pick in picks.where((p) => p.userId == myId))
                    if (formation.slotById(pick.slotId) != null &&
                        playersById[pick.playerId] != null)
                      pick.slotId: playersById[pick.playerId]!,
              };
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() => _xi = seeded);
              });
            }

            final locked = myMember?.xiLocked ?? false;
            final editable = room.status == RoomStatus.manager && !locked;
            final chem = evaluateChemistry(
              formation: formation,
              xiBySlot: _xi,
              clubsById: clubsById,
              manager: manager,
            );
            final usedIds = _xi.values.map((p) => p.id).toSet();
            final bench = roster.where((p) => !usedIds.contains(p.id)).toList()
              ..sort((a, b) => b.overall.compareTo(a.overall));
            final allLocked =
                members.isNotEmpty && members.every((m) => m.xiLocked);
            final isHost = room.hostId == myId;

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                SectionCard(
                  highlight: chem.total >= 70,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TagPill(
                            room.status == RoomStatus.manager
                                ? (locked ? 'XI locked' : 'Pick your XI')
                                : 'Starting XI',
                            tone: locked ? TagTone.lime : TagTone.warning,
                          ),
                          const Spacer(),
                          Text('Squad ${roster.length}', style: text.bodySmall),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${chem.total}',
                            style: TextStyle(
                              color: chem.total >= 70
                                  ? GafferColors.lime
                                  : chem.total >= 40
                                  ? GafferColors.warning
                                  : GafferColors.danger,
                              fontSize: 48,
                              fontWeight: FontWeight.w900,
                              height: 1,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 7, left: 6),
                            child: Text('chemistry', style: text.bodySmall),
                          ),
                          const Spacer(),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Rating ${chem.averageRating}',
                                style: text.titleSmall,
                              ),
                              Text(
                                'Projected ${chem.projectedStrength.toStringAsFixed(1)}',
                                style: text.bodySmall?.copyWith(
                                  color: GafferColors.lime,
                                ),
                              ),
                              Text(
                                'Base ${chem.base} · Mgr +${chem.managerBonus}',
                                style: text.bodySmall,
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _presetButton(
                            context,
                            'Best XI',
                            XiObjective.rating,
                            formation,
                            roster,
                            clubsById,
                            manager,
                            editable,
                          ),
                          _presetButton(
                            context,
                            'Best chemistry',
                            XiObjective.chemistry,
                            formation,
                            roster,
                            clubsById,
                            manager,
                            editable,
                          ),
                          _presetButton(
                            context,
                            'Balanced',
                            XiObjective.projected,
                            formation,
                            roster,
                            clubsById,
                            manager,
                            editable,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        TacticalPitch(
                          formation: formation,
                          height: 480,
                          playersBySlot: {
                            for (final slot in formation.slots)
                              slot.id: _xi[slot.id],
                          },
                          links: pitchLinksFor(chem),
                          chemBySlot: {
                            for (final p in chem.players) p.slotId: p.chem,
                          },
                          onSlotTap: editable
                              ? (slot) => _onSlotTap(slot, locked, formation)
                              : null,
                        ),
                        if (manager != null)
                          Positioned(
                            top: -14,
                            right: 10,
                            child: ManagerChip(
                              manager: manager,
                              club: clubsById[manager.mainClubId],
                              bonus: chem.managerBonus,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  editable
                      ? 'Tap a bench player, then a pitch slot to swap them in.'
                      : room.status != RoomStatus.manager
                      ? 'Starters come from the draft (${roster.length}-man squads lock starters in the manager phase).'
                      : 'XI locked. Unlock to change it.',
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
                const SizedBox(height: 20),
                Text('Bench', style: text.titleMedium),
                const SizedBox(height: 12),
                if (bench.isEmpty)
                  Text('Bench is empty.', style: text.bodyMedium)
                else
                  SizedBox(
                    height: 150,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: bench.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        final player = bench[index];
                        return SizedBox(
                          width: 216,
                          child: PlayerCard(
                            player: player,
                            club: clubsById[player.clubId],
                            compact: true,
                            selected: _selectedBenchId == player.id,
                            onTap: editable
                                ? () => _onBenchTap(player, locked)
                                : null,
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 24),
                Text('Manager', style: text.titleMedium),
                const SizedBox(height: 6),
                Text(
                  'Main-club starters boost chemistry most (max +15).',
                  style: text.bodySmall,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 86,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: kManagers.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final m = kManagers[index];
                      final selected = _managerId == m.id;
                      final bonus = managerBonusFor(
                        _xi.values.toList(),
                        m,
                        clubsById: clubsById,
                      );
                      final club = clubsById[m.mainClubId];
                      return InkWell(
                        onTap: locked
                            ? null
                            : () => unawaited(_setManager(m.id)),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 168,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: GafferColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? GafferColors.lime
                                  : GafferColors.outline,
                              width: selected ? 1.6 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  if (club != null)
                                    ClubBadge(
                                      club: club,
                                      size: 26,
                                      showShort: false,
                                    ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      m.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.titleSmall,
                                    ),
                                  ),
                                ],
                              ),
                              const Spacer(),
                              Text(
                                '+$bonus chemistry',
                                style: TextStyle(
                                  color: bonus > 0
                                      ? GafferColors.lime
                                      : GafferColors.muted,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 24),
                if (room.status == RoomStatus.manager) ...[
                  if (locked)
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => unawaited(_save(lock: false)),
                      child: const Text('Unlock XI'),
                    )
                  else ...[
                    FilledButton(
                      onPressed: _busy || _xi.length != 11
                          ? null
                          : () => unawaited(_save(lock: true)),
                      child: Text(
                        _xi.length != 11
                            ? 'XI incomplete (${_xi.length}/11)'
                            : 'Lock starting XI',
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => unawaited(_save(lock: false)),
                      child: const Text('Save draft XI'),
                    ),
                  ],
                ],
                if (isHost && room.status == RoomStatus.manager) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: allLocked && !_busy
                        ? () async {
                            final router = GoRouter.of(context);
                            try {
                              await ref
                                  .read(roomRepositoryProvider)
                                  .startTournament(room.id);
                              if (mounted) {
                                _snack('Tournament started');
                                router.go('/room/${room.id}/tournament');
                              }
                            } catch (error) {
                              if (mounted) _snack(friendlyRoomError(error));
                            }
                          }
                        : null,
                    icon: const Icon(Icons.emoji_events_outlined, size: 19),
                    label: Text(
                      allLocked
                          ? 'Start tournament'
                          : 'Waiting for all XI locks…',
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _presetButton(
    BuildContext context,
    String label,
    XiObjective objective,
    Formation formation,
    List<Player> roster,
    Map<String, Club> clubsById,
    GafferManager? manager,
    bool editable,
  ) {
    return OutlinedButton(
      onPressed: !editable || roster.isEmpty
          ? null
          : () {
              final optimized = optimizeXi(
                formation: formation,
                roster: roster,
                clubsById: clubsById,
                seedXi: _xi,
                manager: manager,
                objective: objective,
              );
              if (optimized.length == 11) {
                setState(() {
                  _xi = optimized;
                  _selectedBenchId = null;
                  _selectedStarterSlot = null;
                });
              }
            },
      child: Text(label),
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
