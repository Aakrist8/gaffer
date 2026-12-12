import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';
import '../../data/models/room.dart';
import '../../data/repositories/room_repository.dart';
import '../squad/formation.dart';

class LobbyScreen extends ConsumerStatefulWidget {
  const LobbyScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends ConsumerState<LobbyScreen> {
  /// Rooms whose order wheel already auto-opened this session, so coming
  /// back from the wheel to the lobby does not loop.
  static final Set<String> _wheelAutoShown = {};

  Timer? _heartbeatTimer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(_beat().catchError((_) {}));
    });
  }

  Future<void> _beat() async {
    await ref.read(roomRepositoryProvider).heartbeat(widget.roomId);
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    super.dispose();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      return true;
    } catch (error) {
      if (mounted) _snack(friendlyRoomError(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _copyCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
    _snack('Room code $code copied');
  }

  void _shareInvite(Room room) {
    final link = '${Uri.base.origin}/#/join/${room.code}';
    Clipboard.setData(
      ClipboardData(
        text:
            'Join my Gaffer draft (${room.maxPlayers} players, '
            '${Formation.byId(room.formationId).name}): $link — code ${room.code}',
      ),
    );
    _snack('Invite copied — paste it to your friends');
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final repo = ref.watch(roomRepositoryProvider);
    final myId = repo.currentUserId;
    final roomAsync = ref.watch(roomStreamProvider(widget.roomId));
    final membersAsync = ref.watch(roomMembersStreamProvider(widget.roomId));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/play'),
        ),
        title: const Text('Draft lobby'),
        actions: [
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    final router = GoRouter.of(context);
                    final ok = await _run(() => repo.leaveRoom(widget.roomId));
                    if (ok && mounted) router.go('/play');
                  },
            child: const Text('Leave'),
          ),
        ],
      ),
      body: SafeArea(
        child: roomAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _CenteredMessage(
            title: 'Could not load this room',
            body: friendlyRoomError(error),
          ),
          data: (room) {
            if (room == null) {
              return _CenteredMessage(
                title: 'Room closed',
                body:
                    'This room no longer exists — the host left or the '
                    'draft finished elsewhere.',
                actionLabel: 'Back to play',
                onAction: () => context.go('/play'),
              );
            }

            if (room.status == RoomStatus.drafting &&
                !_wheelAutoShown.contains(room.id)) {
              _wheelAutoShown.add(room.id);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) context.go('/room/${room.id}/wheel');
              });
            }

            final members = membersAsync.value ?? const <RoomMember>[];
            final me = members.where((m) => m.userId == myId).firstOrNull;
            final isHost = room.hostId == myId;
            final allReady =
                members.isNotEmpty && members.every((m) => m.isReady);
            final canStart =
                isHost &&
                room.isLobby &&
                members.length >= 2 &&
                allReady &&
                members.isNotEmpty;
            final formation = Formation.byId(room.formationId);

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                SectionCard(
                  highlight: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TagPill(room.status.label, tone: TagTone.lime),
                          const Spacer(),
                          TagPill(formation.name),
                          const SizedBox(width: 8),
                          TagPill(
                            '${room.playerCount}/${room.maxPlayers}',
                            tone: TagTone.neutral,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Room code',
                        style: text.bodySmall?.copyWith(
                          color: GafferColors.muted,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            room.code,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 40,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 8,
                              color: GafferColors.lime,
                              height: 1,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Copy code',
                            onPressed: () => _copyCode(room.code),
                            icon: const Icon(Icons.copy),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (room.isLobby) ...[
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => _shareInvite(room),
                            icon: const Icon(Icons.share, size: 18),
                            label: const Text('Copy invite message'),
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],
                      if (me != null && room.isLobby)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _run(
                                    () => repo.setReady(room.id, !me.isReady),
                                  ),
                            icon: Icon(
                              me.isReady
                                  ? Icons.check_circle
                                  : Icons.circle_outlined,
                              size: 19,
                            ),
                            label: Text(
                              me.isReady ? 'You are ready' : 'Tap when ready',
                            ),
                          ),
                        ),
                      if (!room.isLobby) ...[
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => context.go(
                              room.status == RoomStatus.drafting
                                  ? '/room/${room.id}/wheel'
                                  : '/room/${room.id}/draft',
                            ),
                            icon: const Icon(Icons.sports_soccer, size: 19),
                            label: Text(
                              room.status == RoomStatus.drafting
                                  ? 'Order wheel'
                                  : 'View final XIs',
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                context.go('/room/${room.id}/squad'),
                            icon: const Icon(Icons.groups_outlined, size: 18),
                            label: const Text('Squad & chemistry'),
                          ),
                        ),
                        if (room.status == RoomStatus.tournament ||
                            room.status == RoomStatus.done) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () =>
                                  context.go('/room/${room.id}/tournament'),
                              icon: const Icon(
                                Icons.emoji_events_outlined,
                                size: 18,
                              ),
                              label: Text(
                                room.status == RoomStatus.done
                                    ? 'View results'
                                    : 'Tournament bracket',
                              ),
                            ),
                          ),
                        ],
                        if (room.status == RoomStatus.manager) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () =>
                                  context.go('/room/${room.id}/manager'),
                              icon: const Icon(
                                Icons.admin_panel_settings_outlined,
                                size: 18,
                              ),
                              label: const Text('Manager phase — pick your XI'),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                      ],
                      if (isHost && room.isLobby) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: canStart && !_busy
                                ? () => _run(
                                    () async => ref
                                        .read(roomRepositoryProvider)
                                        .startDraft(room.id),
                                  )
                                : null,
                            icon: const Icon(Icons.play_arrow, size: 20),
                            label: Text(
                              members.length < 2
                                  ? 'Waiting for players…'
                                  : allReady
                                  ? 'Start the draft'
                                  : 'Waiting for ready taps…',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text('Players', style: text.titleMedium),
                const SizedBox(height: 12),
                SectionCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: membersAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(20),
                      child: LinearProgressIndicator(minHeight: 3),
                    ),
                    error: (error, _) => Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(friendlyRoomError(error)),
                    ),
                    data: (members) => Column(
                      children: [
                        for (var i = 0; i < members.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _MemberRow(
                            member: members[i],
                            isHost: members[i].userId == room.hostId,
                            isMe: members[i].userId == myId,
                          ),
                        ],
                        if (members.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('Nobody here yet.'),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Presence refreshes every 15 seconds. If a friend shows '
                  'offline, they can reopen the invite link to reclaim '
                  'their seat.',
                  style: text.bodySmall?.copyWith(color: GafferColors.muted),
                ),
                if (!room.isLobby) ...[
                  const SizedBox(height: 24),
                  Text('Draft order', style: text.titleMedium),
                  const SizedBox(height: 12),
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < room.draftOrder.length; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              children: [
                                Text(
                                  '${i + 1}',
                                  style: const TextStyle(
                                    color: GafferColors.lime,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Text(
                                  _nameFor(room.draftOrder[i], members),
                                  style: text.titleSmall,
                                ),
                                if (room.draftOrder[i] == myId) ...[
                                  const SizedBox(width: 8),
                                  const TagPill('You', tone: TagTone.lime),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: 12),
                        Text(
                          'Order wheel and club roulette arrive in Session 3. '
                          'Pick 1 is on the clock next session.',
                          style: text.bodySmall,
                        ),
                      ],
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

  String _nameFor(String userId, List<RoomMember> members) {
    for (final member in members) {
      if (member.userId == userId) return member.displayName;
    }
    return 'Player';
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.isHost,
    required this.isMe,
  });

  final RoomMember member;
  final bool isHost;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final initials = member.displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Stack(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: GafferColors.surfaceHigh,
                child: Text(
                  initials.isEmpty ? 'G' : initials,
                  style: const TextStyle(
                    color: GafferColors.steel,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: member.isOnline
                        ? GafferColors.lime
                        : GafferColors.muted,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: GafferColors.background,
                      width: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        member.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 8),
                      const TagPill('You', tone: TagTone.lime),
                    ],
                    if (isHost) ...[
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.emoji_events_outlined,
                        size: 15,
                        color: GafferColors.lime,
                      ),
                    ],
                  ],
                ),
                Text(
                  'Seat ${member.slot + 1} · ${member.isOnline ? 'online' : 'away'}',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: GafferColors.muted),
                ),
              ],
            ),
          ),
          TagPill(
            member.isReady ? 'Ready' : 'Not ready',
            tone: member.isReady ? TagTone.lime : TagTone.warning,
          ),
        ],
      ),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({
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
