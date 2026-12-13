import '../squad/formation.dart';

/// 2D point in normalised landscape pitch coordinates:
/// x = 0 (left goal) .. 1 (right goal), y = 0 (top touchline) .. 1 (bottom).
class Pt {
  const Pt(this.x, this.y);

  final double x;
  final double y;

  Pt lerp(Pt other, double t) =>
      Pt(x + (other.x - x) * t, y + (other.y - y) * t);

  @override
  bool operator ==(Object other) =>
      other is Pt && (other.x - x).abs() < 1e-9 && (other.y - y).abs() < 1e-9;

  @override
  int get hashCode => Object.hash(x, y);
}

/// Portrait formation slot -> landscape position.
/// Team 1 attacks right (own goal left), Team 2 attacks left.
/// Portrait y=0 is the attacking end, y=1 the own goal, so for a
/// right-attacking team landscape x = 1 - y (GK near 0, ST near 1);
/// mirrored for the left-attacking team.
Pt landscapePos(FormationSlot slot, {required bool attackingRight}) {
  return attackingRight ? Pt(1 - slot.y, slot.x) : Pt(slot.y, slot.x);
}

/// Stable 32-bit string hash (FNV-1a) for deterministic visual jitter.
int fnv1a32(String s) {
  var h = 2166136261;
  for (var i = 0; i < s.length; i++) {
    h ^= s.codeUnitAt(i);
    h = (h * 16777619) & 0xffffffff;
  }
  return h;
}

/// Ball position during quiet play (no chance this minute): possession
/// circulates through [orderedSpots] (field players in progression
/// order) over a 3-minute cycle, forward then back — so the ball is
/// always moving between player to player instead of sitting centred.
Pt idleBallPosition(double playMinute, List<Pt> orderedSpots) {
  if (orderedSpots.isEmpty) return const Pt(0.5, 0.5);
  if (orderedSpots.length == 1) return orderedSpots.first;
  final within = (playMinute % 3) / 3;
  final phase = within < 0.5 ? within * 2 : 2 - 2 * within;
  final scaled = phase * (orderedSpots.length - 1);
  final idx = scaled.floor().clamp(0, orderedSpots.length - 2);
  return orderedSpots[idx].lerp(
    orderedSpots[idx + 1],
    (scaled - idx).clamp(0.0, 1.0),
  );
}
