import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/section_card.dart';
import '../../data/repositories/room_repository.dart';
import '../squad/formation.dart';

class CreateRoomScreen extends ConsumerStatefulWidget {
  const CreateRoomScreen({super.key});

  @override
  ConsumerState<CreateRoomScreen> createState() => _CreateRoomScreenState();
}

class _CreateRoomScreenState extends ConsumerState<CreateRoomScreen> {
  final _nameController = TextEditingController();
  int _maxPlayers = 4;
  String _formationId = Formation.fourThreeThree.id;
  bool _busy = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showError('Enter your name first — friends see this in the lobby.');
      return;
    }

    setState(() => _busy = true);
    try {
      final room = await ref
          .read(roomRepositoryProvider)
          .createRoom(
            maxPlayers: _maxPlayers,
            formationId: _formationId,
            displayName: name,
          );
      if (!mounted) return;
      context.go('/room/${room.id}');
    } catch (error) {
      if (mounted) _showError(friendlyRoomError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/play'),
        ),
        title: const Text('Create room'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text('Host a draft', style: text.displaySmall),
            const SizedBox(height: 8),
            Text(
              'You get a 6-character code. Share it, wait for friends, '
              'then start when everyone is ready.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 24),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Your name', style: text.titleSmall),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _nameController,
                    maxLength: 24,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Alex',
                      counterText: '',
                      filled: true,
                      fillColor: GafferColors.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                        borderSide: BorderSide(color: GafferColors.outline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                        borderSide: BorderSide(color: GafferColors.outline),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                        borderSide: BorderSide(color: GafferColors.lime),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text('Players', style: text.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    'Including you. 2-10 friends, odd numbers get a bye later.',
                    style: text.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  _CountStepper(
                    value: _maxPlayers,
                    onChanged: (v) => setState(() => _maxPlayers = v),
                  ),
                  const SizedBox(height: 22),
                  Text('Formation', style: text.titleSmall),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final formation in Formation.values)
                        _ChoiceChip(
                          label: formation.name,
                          selected: _formationId == formation.id,
                          onTap: () =>
                              setState(() => _formationId = formation.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy ? null : _create,
                      child: _busy
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Create room'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  size: 15,
                  color: GafferColors.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'The server generates the code and, later, the draft '
                    'order. Nothing on this screen can be client-faked.',
                    style: text.bodySmall?.copyWith(color: GafferColors.muted),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CountStepper extends StatelessWidget {
  const _CountStepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _StepButton(
          icon: Icons.remove,
          onPressed: value <= 2 ? null : () => onChanged(value - 1),
        ),
        Expanded(
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: GafferColors.ink,
              fontSize: 28,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        _StepButton(
          icon: Icons.add,
          onPressed: value >= 10 ? null : () => onChanged(value + 1),
        ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Icon(icon, size: 18),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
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
