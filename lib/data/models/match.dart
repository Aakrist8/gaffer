// Match/result models mirroring the simulate-match Edge Function output
// (stored in public.matches.result_json). See SIMULATION_FORMULA.md.

enum MatchStatus {
  pending,
  live,
  played,
  bye;

  static MatchStatus fromWire(Object? value) {
    final wire = value?.toString() ?? 'pending';
    for (final s in MatchStatus.values) {
      if (s.name == wire) return s;
    }
    return MatchStatus.pending;
  }
}

class GafferMatch {
  const GafferMatch({
    required this.id,
    required this.roomId,
    required this.round,
    required this.matchNumber,
    required this.team1UserId,
    required this.team2UserId,
    required this.status,
    required this.score1,
    required this.score2,
    required this.winnerId,
    required this.result,
    this.startedAt,
    this.clockMinute = 0,
  });

  factory GafferMatch.fromJson(Map<String, dynamic> json) => GafferMatch(
    id: json['id'] as String,
    roomId: json['room_id'] as String,
    round: (json['round'] as num).toInt(),
    matchNumber: (json['match_number'] as num).toInt(),
    team1UserId: json['team1_user_id'] as String?,
    team2UserId: json['team2_user_id'] as String?,
    status: MatchStatus.fromWire(json['status']),
    score1: (json['score1'] as num?)?.toInt(),
    score2: (json['score2'] as num?)?.toInt(),
    winnerId: json['winner_id'] as String?,
    result: json['result_json'] is Map
        ? MatchResult.fromJson(
            (json['result_json'] as Map).map(
              (k, v) => MapEntry(k.toString(), v),
            ),
          )
        : null,
    startedAt: json['started_at'] == null
        ? null
        : DateTime.tryParse(json['started_at'].toString()),
    clockMinute: (json['clock_minute'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String roomId;
  final int round;
  final int matchNumber;
  final String? team1UserId;
  final String? team2UserId;
  final MatchStatus status;
  final int? score1;
  final int? score2;
  final String? winnerId;
  final MatchResult? result;
  final DateTime? startedAt;
  final int clockMinute;

  bool get isBye => status == MatchStatus.bye;
  bool get isPlayed => status == MatchStatus.played;
  bool get isPending => status == MatchStatus.pending;
  bool get isLive => status == MatchStatus.live;
}

class TeamScore {
  const TeamScore({
    required this.userId,
    required this.goals,
    required this.xg,
  });

  factory TeamScore.fromJson(Map<String, dynamic> json) => TeamScore(
    userId: json['userId'] as String,
    goals: (json['goals'] as num).toInt(),
    xg: (json['xg'] as num?)?.toDouble() ?? 0,
  );

  final String userId;
  final int goals;
  final double xg;
}

class PensKick {
  const PensKick({
    required this.teamUserId,
    required this.playerId,
    required this.scored,
  });

  factory PensKick.fromJson(Map<String, dynamic> json) => PensKick(
    teamUserId: json['teamUserId'] as String,
    playerId: json['playerId'] as String,
    scored: json['scored'] as bool? ?? false,
  );

  final String teamUserId;
  final String playerId;
  final bool scored;
}

class PensResult {
  const PensResult({
    required this.team1,
    required this.team2,
    required this.kicks,
  });

  factory PensResult.fromJson(Map<String, dynamic> json) => PensResult(
    team1: (json['team1'] as num).toInt(),
    team2: (json['team2'] as num).toInt(),
    kicks: ((json['kicks'] as List?) ?? const [])
        .map(
          (e) => PensKick.fromJson(
            (e as Map).map((k, v) => MapEntry(k.toString(), v)),
          ),
        )
        .toList(),
  );

  final int team1;
  final int team2;
  final List<PensKick> kicks;
}

class MatchEvent {
  const MatchEvent({
    required this.minute,
    required this.type,
    required this.teamUserId,
    required this.playerId,
    this.assistId,
    this.chainIds = const [],
  });

  factory MatchEvent.fromJson(Map<String, dynamic> json) {
    final payload = json['payload'];
    final chainRaw = payload is Map ? payload['chain'] : null;
    return MatchEvent(
      minute: (json['minute'] as num).toInt(),
      type: json['type'] as String,
      teamUserId:
          json['teamUserId']?.toString() ??
          json['team_user_id']?.toString() ??
          '',
      playerId:
          json['playerId']?.toString() ?? json['player_id']?.toString() ?? '',
      assistId: json['assistId']?.toString() ?? json['assist_id']?.toString(),
      chainIds: chainRaw is List
          ? chainRaw.map((e) => e.toString()).toList()
          : const [],
    );
  }

  final int minute;
  final String
  type; // goal | save | miss | yellow_card | red_card | pen_scored | pen_missed
  final String teamUserId;
  final String playerId;
  final String? assistId;

  /// Teammate ids the ball passes through before the shot (live payload).
  final List<String> chainIds;

  bool get isGoal => type == 'goal';
  bool get isChance => type == 'goal' || type == 'save' || type == 'miss';
  bool get isPen => type == 'pen_scored' || type == 'pen_missed';
}

class MatchResult {
  const MatchResult({
    required this.team1,
    required this.team2,
    required this.winnerId,
    required this.wentExtraTime,
    required this.pens,
    required this.events,
    required this.ratings,
    required this.motm,
    required this.engineVersion,
    this.team1PlayerIds = const [],
    this.team2PlayerIds = const [],
    this.team1Xi = const [],
    this.team2Xi = const [],
  });

  factory MatchResult.fromJson(Map<String, dynamic> json) => MatchResult(
    team1: TeamScore.fromJson(
      (json['team1'] as Map).map((k, v) => MapEntry(k.toString(), v)),
    ),
    team2: TeamScore.fromJson(
      (json['team2'] as Map).map((k, v) => MapEntry(k.toString(), v)),
    ),
    winnerId: json['winnerId'] as String,
    wentExtraTime: json['wentExtraTime'] as bool? ?? false,
    pens: json['pens'] is Map
        ? PensResult.fromJson(
            (json['pens'] as Map).map((k, v) => MapEntry(k.toString(), v)),
          )
        : null,
    events: ((json['events'] as List?) ?? const [])
        .map(
          (e) => MatchEvent.fromJson(
            (e as Map).map((k, v) => MapEntry(k.toString(), v)),
          ),
        )
        .toList(),
    ratings: ((json['ratings'] as Map?) ?? const {}).map(
      (k, v) => MapEntry(k.toString(), (v as num).toDouble()),
    ),
    motm: json['motm'] as String?,
    engineVersion: json['engineVersion'] as String? ?? '',
    team1PlayerIds: _xiPlayerIds(json, 'team1'),
    team2PlayerIds: _xiPlayerIds(json, 'team2'),
    team1Xi: _xiEntries(json, 'team1'),
    team2Xi: _xiEntries(json, 'team2'),
  );

  static List<MatchXiEntry> _xiEntries(
    Map<String, dynamic> json,
    String teamKey,
  ) {
    final inputs = json['inputs'];
    if (inputs is! Map) return const [];
    final team = inputs[teamKey];
    if (team is! Map) return const [];
    final xi = team['xi'];
    if (xi is! List) return const [];
    return [
      for (final e in xi)
        if (e is Map && e['player'] is Map)
          MatchXiEntry(
            slotId: (e['slotId'] ?? '').toString(),
            playerId: ((e['player'] as Map)['id'] ?? '').toString(),
          ),
    ].where((e) => e.playerId.isNotEmpty).toList();
  }

  static List<String> _xiPlayerIds(Map<String, dynamic> json, String teamKey) {
    final inputs = json['inputs'];
    if (inputs is! Map) return const [];
    final team = inputs[teamKey];
    if (team is! Map) return const [];
    final xi = team['xi'];
    if (xi is! List) return const [];
    return [
      for (final e in xi)
        if (e is Map && e['player'] is Map)
          ((e['player'] as Map)['id'] ?? '').toString(),
    ].where((id) => id.isNotEmpty).toList();
  }

  final TeamScore team1;
  final TeamScore team2;
  final String winnerId;
  final bool wentExtraTime;
  final PensResult? pens;
  final List<MatchEvent> events;
  final Map<String, double> ratings;
  final String? motm;
  final String engineVersion;
  final List<String> team1PlayerIds;
  final List<String> team2PlayerIds;
  final List<MatchXiEntry> team1Xi;
  final List<MatchXiEntry> team2Xi;
}

/// One starter in the stored match inputs (slot + player id).
class MatchXiEntry {
  const MatchXiEntry({required this.slotId, required this.playerId});

  final String slotId;
  final String playerId;
}
