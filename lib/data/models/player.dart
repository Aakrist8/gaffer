// Immutable domain models for the bundled player pool.
//
// Attribute values are our own estimates, on a 0–99 scale. Overall rating
// is **derived** from the six attributes with position weights, never
// stored, so the pool stays consistent as attributes are tuned.

// The six attributes, in display/storage order: PAC SHO PAS DRI DEF PHY.
class Attributes {
  const Attributes({
    required this.pace,
    required this.shooting,
    required this.passing,
    required this.dribbling,
    required this.defending,
    required this.physical,
  });

  factory Attributes.fromList(List<int> a) => Attributes(
    pace: a[0],
    shooting: a[1],
    passing: a[2],
    dribbling: a[3],
    defending: a[4],
    physical: a[5],
  );

  final int pace;
  final int shooting;
  final int passing;
  final int dribbling;
  final int defending;
  final int physical;

  List<int> get values => [
    pace,
    shooting,
    passing,
    dribbling,
    defending,
    physical,
  ];

  static const labels = ['PAC', 'SHO', 'PAS', 'DRI', 'DEF', 'PHY'];

  Attributes copyWith({
    int? pace,
    int? shooting,
    int? passing,
    int? dribbling,
    int? defending,
    int? physical,
  }) => Attributes(
    pace: pace ?? this.pace,
    shooting: shooting ?? this.shooting,
    passing: passing ?? this.passing,
    dribbling: dribbling ?? this.dribbling,
    defending: defending ?? this.defending,
    physical: physical ?? this.physical,
  );

  @override
  bool operator ==(Object other) =>
      other is Attributes && values.join(',') == other.values.join(',');

  @override
  int get hashCode =>
      Object.hash(pace, shooting, passing, dribbling, defending, physical);
}

/// Position-weighted overall rating per primary position.
/// Weights are in PAC/SHO/PAS/DRI/DEF/PHY order and always sum to 1.
abstract final class OverallWeights {
  static const Map<String, List<double>> byPosition = {
    'GK': [0.05, 0.0, 0.15, 0.05, 0.55, 0.20],
    'RB': [0.18, 0.02, 0.16, 0.12, 0.38, 0.14],
    'CB': [0.08, 0.02, 0.12, 0.04, 0.56, 0.18],
    'LB': [0.18, 0.02, 0.16, 0.12, 0.38, 0.14],
    'CDM': [0.08, 0.08, 0.24, 0.12, 0.36, 0.12],
    'CM': [0.12, 0.12, 0.30, 0.18, 0.16, 0.12],
    'CAM': [0.14, 0.16, 0.30, 0.28, 0.06, 0.06],
    'LW': [0.28, 0.18, 0.16, 0.26, 0.03, 0.09],
    'ST': [0.20, 0.36, 0.10, 0.18, 0.02, 0.14],
    'RW': [0.28, 0.18, 0.16, 0.26, 0.03, 0.09],
  };

  static double weightSum(String position) =>
      (byPosition[position] ?? byPosition['CM']!).fold(0, (a, b) => a + b);

  static int overall(String position, Attributes attrs) {
    final weights = byPosition[position] ?? byPosition['CM']!;
    final values = attrs.values;
    var total = 0.0;
    for (var i = 0; i < 6; i++) {
      total += weights[i] * values[i];
    }
    return total.round().clamp(0, 99);
  }
}

class Player {
  const Player({
    required this.id,
    required this.name,
    required this.position,
    required this.altPositions,
    required this.clubId,
    required this.nation,
    required this.era,
    required this.firstActiveYear,
    required this.attributes,
    required this.marketValueM,
    required this.isLegend,
  });

  factory Player.fromJson(Map<String, dynamic> json) => Player(
    id: json['id'] as String,
    name: json['name'] as String,
    position: json['pos'] as String,
    altPositions: (json['alt'] as List).map((e) => e as String).toList(),
    clubId: json['club'] as String,
    nation: json['nation'] as String,
    era: json['era'] as String,
    firstActiveYear: json['year'] as int,
    attributes: Attributes.fromList(
      (json['attrs'] as List).map((e) => (e as num).toInt()).toList(),
    ),
    marketValueM: (json['value_m'] as num).toDouble(),
    isLegend: json['legend'] as bool? ?? false,
  );

  final String id;
  final String name;
  final String position;
  final List<String> altPositions;
  final String clubId;
  final String nation;
  final String era;
  final int firstActiveYear;
  final Attributes attributes;
  final double marketValueM;
  final bool isLegend;

  /// Derived from attributes + primary position weights.
  int get overall => OverallWeights.overall(position, attributes);

  /// `>= 88` unlocks the elite card treatment.
  bool get isElite => overall >= 88;

  bool canPlay(String pos) => position == pos || altPositions.contains(pos);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'pos': position,
    'alt': altPositions,
    'club': clubId,
    'nation': nation,
    'era': era,
    'year': firstActiveYear,
    'attrs': attributes.values,
    'value_m': marketValueM,
    'legend': isLegend,
  };

  @override
  bool operator ==(Object other) => other is Player && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Player($id, $position, $overall)';
}

class Club {
  const Club({
    required this.id,
    required this.name,
    required this.shortName,
    required this.country,
    required this.league,
    required this.founded,
    required this.tier,
  });

  factory Club.fromJson(Map<String, dynamic> json) => Club(
    id: json['id'] as String,
    name: json['name'] as String,
    shortName: json['short'] as String,
    country: json['country'] as String,
    league: json['league'] as String? ?? '',
    founded: json['founded'] as int,
    tier: json['tier'] as int,
  );

  final String id;
  final String name;
  final String shortName;
  final String country;
  final String league;
  final int founded;

  /// 1 = strongest in spin weighting … 5 = weakest. Unused until drafting.
  final int tier;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'short': shortName,
    'country': country,
    'league': league,
    'founded': founded,
    'tier': tier,
  };

  @override
  bool operator ==(Object other) => other is Club && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
