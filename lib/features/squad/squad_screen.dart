import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/club_badge.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tactical_pitch.dart';
import '../../app/widgets/tag_pill.dart';
import '../../data/models/player.dart';
import '../../data/models/room.dart';
import '../../data/repositories/draft_repository.dart';
import '../../data/repositories/room_repository.dart';
import 'chemistry.dart';
import 'formation.dart';
import 'manager_chip.dart';
import 'managers.dart';

class SquadScreen extends ConsumerStatefulWidget {
  const SquadScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<SquadScreen> createState() => _SquadScreenState();
}

class _SquadScreenState extends ConsumerState<SquadScreen> {
  String? _managerOverride;
  bool _managerTouched = false;

  Future<void> _selectManager(String? managerId) async {
    setState(() {
      _managerTouched = true;
      _managerOverride = managerId;
    });
    try {
      await ref
          .read(roomRepositoryProvider)
          .setManager(widget.roomId, managerId);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('${friendlyRoomError(error)} (kept locally)')),
        );
    }
  }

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
        title: const Text('Squad & chemistry'),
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
            final manager = managerById(
              _managerTouched ? _managerOverride : myMember?.managerId,
            );

            final clubsById = {for (final c in pool.clubs) c.id: c};
            final playersById = {for (final p in pool.players) p.id: p};
            final xiBySlot = <String, Player>{
              for (final pick in picks.where((p) => p.userId == myId))
                if (playersById[pick.playerId] != null)
                  pick.slotId: playersById[pick.playerId]!,
            };
            final formation = Formation.byId(room.formationId);
            final chem = evaluateChemistry(
              formation: formation,
              xiBySlot: xiBySlot,
              clubsById: clubsById,
              manager: manager,
            );

            final lineAvg = <String, int>{
              for (final group in ['GK', 'DEF', 'MID', 'FWD'])
                group: _lineAverage(chem, group),
            };

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                SectionCard(
                  highlight: chem.total >= 70,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('Team chemistry', style: text.titleMedium),
                          const Spacer(),
                          if (chem.managerBonus > 0)
                            TagPill(
                              '+${chem.managerBonus} manager',
                              tone: TagTone.lime,
                            )
                          else
                            const TagPill('No manager'),
                        ],
                      ),
                      const SizedBox(height: 10),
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
                              fontSize: 56,
                              fontWeight: FontWeight.w900,
                              height: 1,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8, left: 6),
                            child: Text('/ 100 base', style: text.bodySmall),
                          ),
                          const Spacer(),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('Base ${chem.base}', style: text.titleSmall),
                              if (manager != null)
                                Text(
                                  '${manager.name} +${chem.managerBonus}',
                                  style: text.bodySmall?.copyWith(
                                    color: GafferColors.lime,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: (chem.total / 115).clamp(0, 1),
                          minHeight: 7,
                          backgroundColor: GafferColors.surfaceHigh,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            chem.total >= 70
                                ? GafferColors.lime
                                : chem.total >= 40
                                ? GafferColors.warning
                                : GafferColors.danger,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _StatChip('XI ${chem.averageRating}'),
                          _StatChip('GK ${lineAvg['GK']}'),
                          _StatChip('DEF ${lineAvg['DEF']}'),
                          _StatChip('MID ${lineAvg['MID']}'),
                          _StatChip('FWD ${lineAvg['FWD']}'),
                          _StatChip(formation.name),
                        ],
                      ),
                      if (xiBySlot.length < 11) ...[
                        const SizedBox(height: 12),
                        Text(
                          'Draft in progress — ${xiBySlot.length}/11 placed. '
                          'Chemistry preview counts open slots as unlinked.',
                          style: text.bodySmall,
                        ),
                      ],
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
                          height: 500,
                          playersBySlot: {
                            for (final slot in formation.slots)
                              slot.id: xiBySlot[slot.id],
                          },
                          links: pitchLinksFor(chem),
                          chemBySlot: {
                            for (final p in chem.players) p.slotId: p.chem,
                          },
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
                const SizedBox(height: 24),
                Row(
                  children: [
                    Text('Manager', style: text.titleMedium),
                    const Spacer(),
                    if (manager != null)
                      TextButton(
                        onPressed: () => unawaited(_selectManager(null)),
                        child: const Text('Clear'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Main-club players boost most. A perfect base plus the '
                  'right manager can push chemistry above 100.',
                  style: text.bodySmall,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 128,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: kManagers.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final m = kManagers[index];
                      final club = clubsById[m.mainClubId];
                      final selected = manager?.id == m.id;
                      final bonus = managerBonusFor(
                        xiBySlot.values.toList(),
                        m,
                        clubsById: clubsById,
                      );
                      return InkWell(
                        onTap: () => unawaited(_selectManager(m.id)),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: 168,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: GafferColors.surface,
                            borderRadius: BorderRadius.circular(16),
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
                                      size: 30,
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
                              const SizedBox(height: 8),
                              Text(
                                club == null
                                    ? m.nation
                                    : '${club.name} · ${m.nation}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall,
                              ),
                              const Spacer(),
                              Text(
                                '+$bonus chemistry',
                                style: TextStyle(
                                  color: bonus > 0
                                      ? GafferColors.lime
                                      : GafferColors.muted,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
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
                Text('Player breakdown', style: text.titleMedium),
                const SizedBox(height: 12),
                SectionCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (var i = 0; i < chem.players.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _BreakdownRow(
                          entry: chem.players[i],
                          clubsById: clubsById,
                        ),
                      ],
                      if (chem.players.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No players placed yet.'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: const [
                    _LegendDot(color: GafferColors.lime, label: 'Same club'),
                    SizedBox(width: 14),
                    _LegendDot(
                      color: GafferColors.warning,
                      label: 'League / country',
                    ),
                    SizedBox(width: 14),
                    _LegendDot(color: GafferColors.danger, label: 'No link'),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  int _lineAverage(TeamChemistry chem, String group) {
    bool inGroup(String pos) => switch (group) {
      'GK' => pos == 'GK',
      'DEF' => pos == 'LB' || pos == 'CB' || pos == 'RB',
      'MID' => pos == 'CDM' || pos == 'CM',
      _ => pos == 'LW' || pos == 'RW' || pos == 'ST',
    };
    final members = chem.players.where((p) => inGroup(p.player.position));
    if (members.isEmpty) return 0;
    return (members.fold<int>(0, (s, p) => s + p.player.overall) /
            members.length)
        .round();
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: GafferColors.surfaceHigh,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GafferColors.outline),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: GafferColors.steel,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 4,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({required this.entry, required this.clubsById});

  final PlayerChemistry entry;
  final Map<String, Club> clubsById;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final club = clubsById[entry.player.clubId];
    final chemColor = entry.chem >= 2.5
        ? GafferColors.lime
        : entry.chem >= 1.5
        ? GafferColors.warning
        : GafferColors.danger;
    final linkParts = <String>[
      if (entry.clubLinks > 0) '${entry.clubLinks} club',
      if (entry.leagueLinks > 0) '${entry.leagueLinks} league',
      if (entry.nationLinks > 0) '${entry.nationLinks} country',
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: GafferColors.surfaceHigh,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              entry.slotId,
              style: const TextStyle(
                color: GafferColors.steel,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${entry.player.name} · ${entry.player.overall}',
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall,
                ),
                Text(
                  [
                    if (club != null) club.name,
                    entry.player.nation,
                    entry.isPrimaryPosition ? 'Primary pos' : 'Alt pos',
                    linkParts.isEmpty ? 'no links' : linkParts.join(' · '),
                  ].join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: GafferColors.muted),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: chemColor.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: chemColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              '${entry.chem.toStringAsFixed(1)}/3',
              style: TextStyle(
                color: chemColor,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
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
