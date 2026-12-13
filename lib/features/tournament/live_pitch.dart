import 'dart:math' as math;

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

/// Builds one possession sequence (ball carrier points in order) for a
/// 3-minute cycle: starts deep, mixes short/back passes with forward
/// progression and the odd long switch of play to the far side.
/// Deterministic per (seedKey, cycle).
List<Pt> idleBallPath(int cycle, List<Pt> orderedSpots, {String seedKey = ''}) {
  if (orderedSpots.isEmpty) return const [Pt(0.5, 0.5)];
  if (orderedSpots.length == 1) return orderedSpots;
  final rng = math.Random(fnv1a32('$seedKey:$cycle'));
  var idx = (orderedSpots.length / 2).floor();
  final path = <Pt>[orderedSpots[idx]];
  final steps = 6 + rng.nextInt(3);
  for (var s = 0; s < steps; s++) {
    final roll = rng.nextDouble();
    int next;
    if (roll < 0.22) {
      // Back pass (recycle).
      next = idx - 1;
    } else if (roll < 0.42) {
      // Sideways/short: nearest spot in y at a similar x.
      var best = idx;
      var bestDy = double.infinity;
      for (var i = 0; i < orderedSpots.length; i++) {
        if (i == idx) continue;
        final dy = (orderedSpots[i].y - orderedSpots[idx].y).abs();
        final dx = (orderedSpots[i].x - orderedSpots[idx].x).abs();
        final score = dy + dx * 0.5;
        if (score < bestDy) {
          bestDy = score;
          best = i;
        }
      }
      next = best;
    } else if (roll < 0.72) {
      // Forward one line.
      next = idx + 1;
    } else if (roll < 0.88) {
      // Long ball forward.
      next = idx + 2;
    } else {
      // Switch of play: farthest spot across the pitch (big dy).
      var best = idx;
      var bestDy = -1.0;
      for (var i = 0; i < orderedSpots.length; i++) {
        final dy = (orderedSpots[i].y - orderedSpots[idx].y).abs();
        if (dy > bestDy) {
          bestDy = dy;
          best = i;
        }
      }
      next = best;
    }
    next = next.clamp(0, orderedSpots.length - 1);
    if (next == idx) {
      // Dribble carry: nudge the ball toward the opponent goal.
      final cur = orderedSpots[idx];
      path.add(
        Pt(cur.x + (idx >= orderedSpots.length / 2 ? 0.03 : 0.015), cur.y),
      );
    } else {
      path.add(orderedSpots[next]);
      idx = next;
    }
  }
  return path;
}

/// Kickoff spot: the player's formation spot compressed into his own
/// half (forwards on the halfway line, everyone behind the ball).
/// Team 1's own half is x<0.5, Team 2's is x>0.5.
Pt kickoffSpot(Pt base, bool isTeam1) {
  return isTeam1
      ? Pt(base.x * 0.55, base.y)
      : Pt(1 - (1 - base.x) * 0.55, base.y);
}

/// Minutes at which play restarts from the centre spot: kickoff (0),
/// second half (45), extra time (120), and the minute after any goal.
bool isKickoffMinute(int minute, Iterable<int> goalMinutes) {
  if (minute == 0 || minute == 45 || minute == 120) return true;
  return goalMinutes.contains(minute - 1);
}

/// Ball position during quiet play (no chance this minute): follows the
/// possession path for the current 3-minute cycle at constant ball
/// speed (long passes take longer), so the ball visibly moves
/// player-to-player — short, back, long and switch passes included.
Pt idleBallPosition(
  double playMinute,
  List<Pt> orderedSpots, {
  String seedKey = '',
}) {
  if (orderedSpots.isEmpty) return const Pt(0.5, 0.5);
  if (orderedSpots.length == 1) return orderedSpots.first;
  final cycle = (playMinute / 3).floor();
  final within = (playMinute % 3) / 3;
  final path = idleBallPath(cycle, orderedSpots, seedKey: seedKey);
  if (path.length == 1) return path.first;

  var total = 0.0;
  final lengths = <double>[];
  for (var i = 0; i < path.length - 1; i++) {
    final d = math.sqrt(
      math.pow(path[i + 1].x - path[i].x, 2) +
          math.pow(path[i + 1].y - path[i].y, 2),
    );
    lengths.add(d);
    total += d;
  }
  if (total <= 0) return path.first;
  var remaining = within * total;
  for (var i = 0; i < lengths.length; i++) {
    if (remaining <= lengths[i]) {
      final t = lengths[i] == 0 ? 0.0 : remaining / lengths[i];
      return path[i].lerp(path[i + 1], t.clamp(0.0, 1.0));
    }
    remaining -= lengths[i];
  }
  return path.last;
}
