import '../../data/models/player.dart';
import 'chemistry.dart';
import 'formation.dart';
import 'managers.dart';

/// What a preset optimises when reshaping the starting XI.
enum XiObjective {
  /// Highest average overall rating, chemistry be damned.
  rating,

  /// Highest chemistry (incl. manager bonus), rating be damned.
  chemistry,

  /// Highest projected strength (rating x chemistry) — the balanced pick.
  projected,
}

/// Picks the best legal swap (starter <-> bench) until no single swap
/// improves the objective. Starts from [seedXi] (the drafted starters)
/// when given, otherwise greedy-assigns scarcest slots first.
///
/// The roster is the full drafted squad (11 starters + bench); every
/// returned XI has exactly one legal player per formation slot.
Map<String, Player> optimizeXi({
  required Formation formation,
  required List<Player> roster,
  required Map<String, Club> clubsById,
  required Map<String, Player> seedXi,
  GafferManager? manager,
  required XiObjective objective,
}) {
  double scoreOf(Map<String, Player> xi) {
    final chem = evaluateChemistry(
      formation: formation,
      xiBySlot: xi,
      clubsById: clubsById,
      manager: manager,
    );
    return switch (objective) {
      XiObjective.rating => chem.averageRating.toDouble(),
      XiObjective.chemistry => chem.total.toDouble(),
      XiObjective.projected => chem.projectedStrength,
    };
  }

  bool legal(Player p, FormationSlot slot) => p.canPlay(slot.position);

  var current = <String, Player>{};
  final used = <String>{};
  // Seed first (always a legal XI from the draft), then fill any gaps.
  for (final slot in formation.slots) {
    final seeded = seedXi[slot.id];
    if (seeded != null && legal(seeded, slot) && used.add(seeded.id)) {
      current[slot.id] = seeded;
    }
  }
  final byScarcity = [...formation.slots]
    ..sort((a, b) {
      final ca = roster.where((p) => legal(p, a)).length;
      final cb = roster.where((p) => legal(p, b)).length;
      return ca.compareTo(cb);
    });
  for (final slot in byScarcity) {
    if (current.containsKey(slot.id)) continue;
    final candidates =
        roster.where((p) => legal(p, slot) && !used.contains(p.id)).toList()
          ..sort((a, b) => b.overall.compareTo(a.overall));
    if (candidates.isEmpty) continue;
    current[slot.id] = candidates.first;
    used.add(candidates.first.id);
  }
  if (current.length != formation.slots.length) return seedXi;

  var currentScore = scoreOf(current);
  for (var iteration = 0; iteration < 40; iteration++) {
    final usedNow = current.values.map((p) => p.id).toSet();
    final bench = roster.where((p) => !usedNow.contains(p.id)).toList();
    String? bestSlotId;
    Player? bestPlayer;
    var bestScore = currentScore;

    for (final slot in formation.slots) {
      for (final candidate in bench) {
        if (!legal(candidate, slot)) continue;
        final trial = {...current, slot.id: candidate};
        final s = scoreOf(trial);
        if (s > bestScore + 1e-9) {
          bestScore = s;
          bestSlotId = slot.id;
          bestPlayer = candidate;
        }
      }
    }
    if (bestSlotId == null || bestPlayer == null) break;
    current = {...current, bestSlotId: bestPlayer};
    currentScore = bestScore;
  }
  return current;
}

/// Projected-strength helper reused by UI/tests.
double projectedOf(
  Formation formation,
  Map<String, Player> xi,
  Map<String, Club> clubsById,
  GafferManager? manager,
) => evaluateChemistry(
  formation: formation,
  xiBySlot: xi,
  clubsById: clubsById,
  manager: manager,
).projectedStrength;
