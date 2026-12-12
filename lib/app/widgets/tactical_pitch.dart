import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../data/models/player.dart';
import '../../features/squad/formation.dart';

/// Tactical pitch with placed players. Portrait, deliberately restrained:
/// deep green-black surface, steel markings, lime only for the team in focus.
class TacticalPitch extends StatelessWidget {
  const TacticalPitch({
    super.key,
    required this.formation,
    required this.playersBySlot,
    this.onSlotTap,
    this.height = 520,
    this.links = const [],
    this.chemBySlot = const {},
  });

  final Formation formation;
  final Map<String, Player?> playersBySlot;
  final ValueChanged<FormationSlot>? onSlotTap;
  final double height;

  /// Chemistry links drawn between tokens (under them).
  final List<PitchLink> links;

  /// Per-slot chemistry 0–3; colours token borders when provided.
  final Map<String, double> chemBySlot;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Container(
          height: height,
          decoration: BoxDecoration(
            color: const Color(0xFF122019),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: GafferColors.outline),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              children: [
                Positioned.fill(child: CustomPaint(painter: _PitchPainter())),
                Positioned.fill(
                  child: CustomPaint(
                    painter: _LinksPainter(formation: formation, links: links),
                  ),
                ),
                for (final slot in formation.slots)
                  _Token(
                    slot: slot,
                    player: playersBySlot[slot.id],
                    chem: chemBySlot[slot.id],
                    pitchWidth: constraints.maxWidth,
                    pitchHeight: height,
                    onTap: onSlotTap == null ? null : () => onSlotTap!(slot),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Token extends StatelessWidget {
  const _Token({
    required this.slot,
    required this.player,
    required this.pitchWidth,
    required this.pitchHeight,
    this.chem,
    this.onTap,
  });

  final FormationSlot slot;
  final Player? player;
  final double pitchWidth;
  final double pitchHeight;
  final double? chem;
  final VoidCallback? onTap;

  Color? get _chemColor {
    final c = chem;
    if (c == null || player == null) return null;
    if (c >= 2.5) return GafferColors.lime;
    if (c >= 1.5) return GafferColors.warning;
    return GafferColors.danger;
  }

  @override
  Widget build(BuildContext context) {
    const tokenWidth = 88.0;
    final left = (slot.x * pitchWidth - tokenWidth / 2).clamp(
      4.0,
      pitchWidth - tokenWidth - 4,
    );
    final top = slot.y * pitchHeight - 30;

    final initials = player == null
        ? slot.position
        : player!.name
              .trim()
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .take(2)
              .map((w) => w[0].toUpperCase())
              .join();

    return Positioned(
      left: left,
      top: top,
      width: tokenWidth,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: player == null
                    ? GafferColors.surfaceHigh.withValues(alpha: 0.85)
                    : GafferColors.background,
                shape: BoxShape.circle,
                border: Border.all(
                  color:
                      _chemColor ??
                      (player?.isElite == true
                          ? GafferColors.lime
                          : GafferColors.steel.withValues(alpha: 0.55)),
                  width: (player?.isElite == true || chem != null) ? 1.8 : 1,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                player == null ? slot.position : initials,
                style: TextStyle(
                  color: player == null
                      ? GafferColors.muted
                      : player!.isElite
                      ? GafferColors.lime
                      : GafferColors.steel,
                  fontSize: player == null ? 10 : 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              player == null ? 'Empty' : _surname(player!.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: GafferColors.ink,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                shadows: [Shadow(color: Colors.black, blurRadius: 6)],
              ),
            ),
            Text(
              player == null
                  ? 'tap to fill'
                  : chem == null
                  ? '${player!.overall} · ${slot.position}'
                  : '${player!.overall} · ${slot.position} · ${chem!.toStringAsFixed(1)}',
              style: TextStyle(
                color: player == null
                    ? GafferColors.muted
                    : (_chemColor ?? GafferColors.steel),
                fontSize: 9,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Cristiano Ronaldo" → "Ronaldo" so pitch tokens stay readable.
String _surname(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  return parts.isEmpty ? name : parts.last;
}

/// A coloured chemistry link between two slots, drawn under the tokens.
class PitchLink {
  const PitchLink(this.fromSlotId, this.toSlotId, this.color);

  final String fromSlotId;
  final String toSlotId;
  final Color color;
}

class _LinksPainter extends CustomPainter {
  _LinksPainter({required this.formation, required this.links});

  final Formation formation;
  final List<PitchLink> links;

  @override
  void paint(Canvas canvas, Size size) {
    final byId = {for (final s in formation.slots) s.id: s};
    Offset centreOf(FormationSlot s) =>
        Offset(s.x * size.width, s.y * size.height - 10);
    for (final link in links) {
      final a = byId[link.fromSlotId];
      final b = byId[link.toSlotId];
      if (a == null || b == null) continue;
      final paint = Paint()
        ..color = link.color.withValues(alpha: 0.85)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(centreOf(a), centreOf(b), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _LinksPainter old) =>
      old.links.length != links.length ||
      old.links.map((l) => '${l.fromSlotId}${l.toSlotId}${l.color}').join() !=
          links.map((l) => '${l.fromSlotId}${l.toSlotId}${l.color}').join();
}

class _PitchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = GafferColors.steel.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final inset = 14.0;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    canvas.drawRect(rect, line);

    // Halfway line and centre circle.
    canvas.drawLine(
      Offset(rect.left, rect.height / 2 + inset),
      Offset(rect.right, rect.height / 2 + inset),
      line,
    );
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      size.width * 0.13,
      line,
    );

    // Boxes at both ends.
    final boxH = rect.height * 0.13;
    final boxW = rect.width * 0.52;
    canvas.drawRect(
      Rect.fromLTWH((size.width - boxW) / 2, rect.top, boxW, boxH),
      line,
    );
    canvas.drawRect(
      Rect.fromLTWH((size.width - boxW) / 2, rect.bottom - boxH, boxW, boxH),
      line,
    );

    // Six-yard boxes.
    final smallH = rect.height * 0.055;
    final smallW = rect.width * 0.28;
    canvas.drawRect(
      Rect.fromLTWH((size.width - smallW) / 2, rect.top, smallW, smallH),
      line,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        (size.width - smallW) / 2,
        rect.bottom - smallH,
        smallW,
        smallH,
      ),
      line,
    );

    // Mowing bands — barely visible, not a gradient.
    final band = Paint()..color = Colors.white.withValues(alpha: 0.018);
    for (var i = 0; i < 10; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(
          rect.left,
          rect.top + rect.height * i / 10,
          rect.width,
          rect.height / 10,
        ),
        band,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PitchPainter oldDelegate) => false;
}
