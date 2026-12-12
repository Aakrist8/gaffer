import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';
import '../../data/models/room.dart';
import '../../data/repositories/room_repository.dart';
import 'order_wheel.dart';

/// Reveals the server-generated draft order one spin at a time:
/// the wheel lands on pick 1, that name leaves the wheel, and it
/// spins again for pick 2 — until the full order is revealed.
class OrderWheelScreen extends ConsumerStatefulWidget {
  const OrderWheelScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<OrderWheelScreen> createState() => _OrderWheelScreenState();
}

class _OrderWheelScreenState extends ConsumerState<OrderWheelScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;

  bool _started = false;
  bool _done = false;
  bool _disposed = false;

  List<String> _allIds = const []; // slot order (wheel arrangement)
  List<String> _remainingIds = const [];
  List<String> _revealedIds = const [];
  List<String> _serverOrderIds = const [];
  Map<String, String> _names = const {};

  double _rotation = 0;
  double _animFrom = 0;
  double _animTo = 0;
  int _highlight = -1;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutQuint)
      ..addListener(() {
        if (_disposed) return;
        setState(() {
          _rotation = _animFrom + (_animTo - _animFrom) * _curve.value;
        });
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          unawaited(_afterLand());
        }
      });
  }

  @override
  void dispose() {
    _disposed = true;
    _controller.dispose();
    super.dispose();
  }

  void _beginIfReady(Room room, List<RoomMember> members) {
    if (_started || room.draftOrder.isEmpty || members.isEmpty) return;
    _started = true;

    final sorted = [...members]..sort((a, b) => a.slot.compareTo(b.slot));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      setState(() {
        _allIds = sorted.map((m) => m.userId).toList();
        _remainingIds = List.of(_allIds);
        _serverOrderIds = List.of(room.draftOrder);
        _names = {for (final m in members) m.userId: m.displayName};
        _revealedIds = const [];
        _done = false;
      });
      unawaited(_spinNext());
    });
  }

  double _normalize(double angle) => angle % (2 * math.pi);

  Future<void> _spinNext() async {
    if (_disposed || _done) return;
    if (_revealedIds.length >= _serverOrderIds.length) {
      if (mounted) setState(() => _done = true);
      return;
    }

    final targetId = _serverOrderIds[_revealedIds.length];
    final idx = _remainingIds.indexOf(targetId);
    if (idx < 0) {
      if (mounted) setState(() => _done = true);
      return;
    }

    final seg = 2 * math.pi / _remainingIds.length;
    final currentMod = _normalize(_rotation);
    // Painter draws segment i from rotation - pi/2 + i*seg, so for its
    // centre to sit under the top pointer: rotation ≡ -(idx + 0.5) * seg.
    final desiredMod = _normalize(-(idx + 0.5) * seg);
    final delta = _normalize(desiredMod - currentMod);

    setState(() {
      _animFrom = _rotation;
      _animTo = _rotation + 3 * 2 * math.pi + delta;
      _highlight = idx;
    });
    _controller.forward(from: 0);
  }

  Future<void> _afterLand() async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (_disposed || !mounted || _done) return;
    final targetId = _serverOrderIds[_revealedIds.length];
    setState(() {
      _revealedIds = [..._revealedIds, targetId];
      _remainingIds = _remainingIds.where((id) => id != targetId).toList();
      _highlight = -1;
    });
    if (_revealedIds.length >= _serverOrderIds.length) {
      setState(() => _done = true);
    } else {
      unawaited(_spinNext());
    }
  }

  void _skipToOrder() {
    _controller.stop();
    if (!mounted) return;
    setState(() {
      _revealedIds = List.of(_serverOrderIds);
      _remainingIds = const [];
      _highlight = -1;
      _done = true;
    });
  }

  String _nameFor(String id) => _names[id] ?? 'Player';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final roomAsync = ref.watch(roomStreamProvider(widget.roomId));
    final membersAsync = ref.watch(roomMembersStreamProvider(widget.roomId));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/room/${widget.roomId}'),
        ),
        title: const Text('Order wheel'),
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
            final members = membersAsync.value ?? const <RoomMember>[];
            _beginIfReady(room, members);

            if (room.draftOrder.isEmpty) {
              return const _Note(
                title: 'Waiting for the host',
                body:
                    'The wheel spins once the host starts the draft. '
                    'Everyone ready, then the host taps Start.',
              );
            }

            final displayIds = _done ? _allIds : _remainingIds;
            final spinning = _controller.isAnimating;

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Center(
                  child: TagPill(
                    _done
                        ? 'Order locked'
                        : spinning
                        ? 'Spinning…'
                        : 'Pick ${_revealedIds.length + 1} of ${_serverOrderIds.length}',
                    tone: TagTone.lime,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _done ? 'That is your draft order' : 'Who picks first?',
                  textAlign: TextAlign.center,
                  style: text.displaySmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'The server already locked this order. The wheel just '
                  'reveals it — one name at a time.',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 28),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final size = math.min(constraints.maxWidth, 480.0);
                    return Center(
                      child: OrderWheel(
                        displayIds: displayIds,
                        nameFor: _nameFor,
                        rotation: _rotation,
                        highlightIndex: highlightForDisplay(),
                        size: size,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 24),
                if (!_done) ...[
                  Text(
                    spinning
                        ? 'Landing on pick ${_revealedIds.length + 1}…'
                        : 'Next up: pick ${_revealedIds.length + 1}',
                    textAlign: TextAlign.center,
                    style: text.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: _skipToOrder,
                      child: const Text('Skip to full order'),
                    ),
                  ),
                ],
                if (_revealedIds.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Draft order', style: text.titleMedium),
                  const SizedBox(height: 12),
                  SectionCard(
                    child: Column(
                      children: [
                        for (var i = 0; i < _revealedIds.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: Row(
                              children: [
                                Text(
                                  '${i + 1}',
                                  style: const TextStyle(
                                    color: GafferColors.lime,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    _nameFor(_revealedIds[i]),
                                    style: text.titleSmall,
                                  ),
                                ),
                                if (i == 0)
                                  const TagPill(
                                    'First pick',
                                    tone: TagTone.lime,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (_done) ...[
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => context.go('/room/${widget.roomId}/draft'),
                    icon: const Icon(Icons.sports_soccer, size: 19),
                    label: const Text('To the draft board'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  int highlightForDisplay() {
    // While animating, highlight lives in _remainingIds coordinates,
    // which is exactly what the painter is drawing (unless done).
    return _done ? -1 : _highlight;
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
