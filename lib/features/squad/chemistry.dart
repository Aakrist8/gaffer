import '../../app/theme.dart';
import '../../app/widgets/tactical_pitch.dart';
import '../../data/models/player.dart';
import 'formation.dart';
import 'managers.dart';

/// Relationship between two linked players, by colour on the pitch.
enum LinkStrength {
  /// Strong link — green: same club, or same league AND same nation.
  club,

  /// Medium link — yellow: same league or same nation (not both).
  related,

  /// No relation — red.
  none,
}

/// One scored link between two filled slots.
class ChemLink {
  const ChemLink({
    required this.fromSlotId,
    required this.toSlotId,
    required this.strength,
    required this.score,
  });

  final String fromSlotId;
  final String toSlotId;
  final LinkStrength strength;

  /// 1.0 same club · 0.75 league+nation · 0.5 league or nation · 0 none.
  final double score;
}

/// Chemistry breakdown for one placed player (0–3 scale).
class PlayerChemistry {
  const PlayerChemistry({
    required this.slotId,
    required this.player,
    required this.positionScore,
    required this.linkScore,
    required this.chem,
    required this.clubLinks,
    required this.leagueLinks,
    required this.nationLinks,
  });

  final String slotId;
  final Player player;

  /// 1.0 primary position · 0.5 alternate position · 0 out of position.
  final double positionScore;

  /// Average link score scaled to 0–2 (empty neighbours score 0).
  final double linkScore;

  /// positionScore + linkScore, clamped 0–3.
  final double chem;

  final int clubLinks;
  final int leagueLinks;
  final int nationLinks;

  bool get isPrimaryPosition => positionScore >= 1;
}

/// Full XI chemistry evaluation.
class TeamChemistry {
  const TeamChemistry({
    required this.players,
    required this.links,
    required this.base,
    required this.managerBonus,
    required this.averageRating,
  });

  final List<PlayerChemistry> players;
  final List<ChemLink> links;

  /// 0–100 without manager.
  final int base;

  /// 0–15 manager bonus; [total] may exceed 100.
  final int managerBonus;

  /// Mean overall rating of placed players (rounded).
  final int averageRating;

  /// Effective team strength used by the simulation (Session 5):
  /// average rating scaled by chemistry (incl. manager bonus, cap 115).
  /// Chem 100 -> x1.05, chem 0 -> x0.95.
  double get projectedStrength =>
      averageRating * (0.95 + 0.10 * (total.clamp(0, 115) / 100));

  int get total => base + managerBonus;

  PlayerChemistry? chemistryFor(String slotId) {
    for (final p in players) {
      if (p.slotId == slotId) return p;
    }
    return null;
  }
}

/// Known league per club id — fallback for rows predating the league
/// column (migration 0003 backfills it).
const Map<String, String> knownLeagueByClub = {
  'bar': 'La Liga',
  'rma': 'La Liga',
  'mun': 'Premier League',
  'mci': 'Premier League',
  'liv': 'Premier League',
  'int': 'Serie A',
  'mil': 'Serie A',
  'bay': 'Bundesliga',
};

String leagueOfClub(String clubId, Map<String, Club> clubsById) {
  final league = clubsById[clubId]?.league ?? '';
  if (league.isNotEmpty) return league;
  return knownLeagueByClub[clubId] ?? '';
}

({LinkStrength strength, double score}) linkBetween(
  Player a,
  Player b,
  Map<String, Club> clubsById,
) {
  if (a.clubId == b.clubId) {
    return (strength: LinkStrength.club, score: 1.0);
  }
  final sameLeague =
      leagueOfClub(a.clubId, clubsById) == leagueOfClub(b.clubId, clubsById) &&
      leagueOfClub(a.clubId, clubsById).isNotEmpty;
  final sameNation = a.nation == b.nation;
  if (sameLeague && sameNation) {
    // Both matches: strong link, shown green like same club
    // (score stays 0.75 — same club at 1.0 is still stronger).
    return (strength: LinkStrength.club, score: 0.75);
  }
  if (sameLeague || sameNation) {
    return (strength: LinkStrength.related, score: 0.5);
  }
  return (strength: LinkStrength.none, score: 0.0);
}

/// Manager bonus 0–15. Per player only the best affinity counts:
/// main club (cap +8 pool) · former club/league (cap +4) · nation (cap +3).
int managerBonusFor(
  List<Player> players,
  GafferManager? manager, {
  Map<String, Club> clubsById = const {},
}) {
  if (manager == null || players.isEmpty) return 0;
  var mainPool = 0;
  var midPool = 0;
  var nationPool = 0;
  for (final player in players) {
    if (player.clubId == manager.mainClubId) {
      mainPool += 2;
    } else if (manager.formerClubIds.contains(player.clubId) ||
        manager.leagues.contains(leagueOfClub(player.clubId, clubsById))) {
      midPool += 1;
    } else if (player.nation == manager.nation) {
      nationPool += 1;
    }
  }
  final main = mainPool > 8 ? 8 : mainPool;
  final mid = midPool > 4 ? 4 : midPool;
  final nation = nationPool > 3 ? 3 : nationPool;
  return main + mid + nation;
}

/// Evaluates chemistry for a (possibly partial) XI: slot id → player.
TeamChemistry evaluateChemistry({
  required Formation formation,
  required Map<String, Player> xiBySlot,
  required Map<String, Club> clubsById,
  GafferManager? manager,
}) {
  final links = <ChemLink>[];
  final scoreByPair = <String, double>{};
  final strengthByPair = <String, LinkStrength>{};

  for (final (aId, bId) in formation.links) {
    final a = xiBySlot[aId];
    final b = xiBySlot[bId];
    if (a == null || b == null) continue;
    final result = linkBetween(a, b, clubsById);
    links.add(
      ChemLink(
        fromSlotId: aId,
        toSlotId: bId,
        strength: result.strength,
        score: result.score,
      ),
    );
    scoreByPair['$aId|$bId'] = result.score;
    scoreByPair['$bId|$aId'] = result.score;
    strengthByPair['$aId|$bId'] = result.strength;
    strengthByPair['$bId|$aId'] = result.strength;
  }

  final players = <PlayerChemistry>[];
  for (final slot in formation.slots) {
    final player = xiBySlot[slot.id];
    if (player == null) continue;

    final positionScore = player.position == slot.position
        ? 1.0
        : player.canPlay(slot.position)
        ? 0.5
        : 0.0;

    final neighbours = formation.neighboursOf(slot.id);
    var total = 0.0;
    var clubLinks = 0;
    var leagueLinks = 0;
    var nationLinks = 0;
    for (final nId in neighbours) {
      final neighbour = xiBySlot[nId];
      if (neighbour == null) continue;
      total += scoreByPair['${slot.id}|$nId'] ?? 0;
      final sameLeague =
          leagueOfClub(player.clubId, clubsById) ==
              leagueOfClub(neighbour.clubId, clubsById) &&
          leagueOfClub(player.clubId, clubsById).isNotEmpty;
      if (player.clubId == neighbour.clubId) {
        clubLinks++;
      } else {
        if (sameLeague) leagueLinks++;
        if (player.nation == neighbour.nation) nationLinks++;
      }
    }
    final linkScore = neighbours.isEmpty
        ? 0.0
        : (total / neighbours.length) * 2;
    var chem = positionScore + linkScore;
    if (chem > 3) chem = 3;
    if (chem < 0) chem = 0;

    players.add(
      PlayerChemistry(
        slotId: slot.id,
        player: player,
        positionScore: positionScore,
        linkScore: linkScore,
        chem: chem,
        clubLinks: clubLinks,
        leagueLinks: leagueLinks,
        nationLinks: nationLinks,
      ),
    );
  }

  final filled = players.length;
  final base = filled == 0
      ? 0
      : ((players.fold<double>(0, (s, p) => s + p.chem) / (filled * 3)) * 100)
            .round();
  final averageRating = filled == 0
      ? 0
      : (players.fold<int>(0, (s, p) => s + p.player.overall) / filled).round();

  return TeamChemistry(
    players: players,
    links: links,
    base: base,
    managerBonus: managerBonusFor(
      players.map((p) => p.player).toList(),
      manager,
      clubsById: clubsById,
    ),
    averageRating: averageRating,
  );
}

/// Maps engine links to pitch colours: club = lime, related = amber,
/// none = red.
List<PitchLink> pitchLinksFor(TeamChemistry chem) => [
  for (final link in chem.links)
    PitchLink(link.fromSlotId, link.toSlotId, switch (link.strength) {
      LinkStrength.club => GafferColors.lime,
      LinkStrength.related => GafferColors.warning,
      LinkStrength.none => GafferColors.danger,
    }),
];
