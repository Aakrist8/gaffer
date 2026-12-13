// Room/member models mirroring supabase/migrations/0001_init.sql.

enum RoomStatus {
  lobby,
  drafting,
  manager,
  xiReady('xi_ready'),
  tournament,
  done;

  const RoomStatus([this.wire = '']);

  final String wire;

  String get label => switch (this) {
    RoomStatus.lobby => 'Lobby',
    RoomStatus.drafting => 'Drafting',
    RoomStatus.manager => 'Manager phase',
    RoomStatus.xiReady => 'XI ready',
    RoomStatus.tournament => 'Tournament',
    RoomStatus.done => 'Done',
  };

  static RoomStatus fromWire(Object? value) {
    final wire = value?.toString() ?? 'lobby';
    for (final status in RoomStatus.values) {
      if (status.name == wire || status.wire == wire) return status;
    }
    return RoomStatus.lobby;
  }
}

class Room {
  const Room({
    required this.id,
    required this.code,
    required this.hostId,
    required this.status,
    required this.maxPlayers,
    required this.playerCount,
    required this.formationId,
    required this.draftOrder,
    required this.currentTurn,
    required this.round,
    required this.pickNumber,
    required this.turnDeadline,
    required this.seed,
    this.spunClubId,
    this.spunPosition,
    this.rerollsUsed = 0,
    this.rosterSize = 11,
    this.turnStartedAt,
    this.championId,
    this.mode = 'present',
  });

  factory Room.fromJson(Map<String, dynamic> json) => Room(
    id: json['id'] as String,
    code: json['code'] as String,
    hostId: json['host_id'] as String,
    status: RoomStatus.fromWire(json['status']),
    maxPlayers: (json['max_players'] as num).toInt(),
    playerCount: (json['player_count'] as num).toInt(),
    formationId: json['formation_id'] as String? ?? '433',
    draftOrder: ((json['draft_order'] as List?) ?? const []).cast<String>(),
    currentTurn: (json['current_turn'] as num?)?.toInt() ?? 0,
    round: (json['round'] as num?)?.toInt() ?? 1,
    pickNumber: (json['pick_number'] as num?)?.toInt() ?? 0,
    turnDeadline: json['turn_deadline'] == null
        ? null
        : DateTime.tryParse(json['turn_deadline'].toString()),
    seed: (json['seed'] as num?)?.toInt(),
    spunClubId: json['spun_club_id'] as String?,
    spunPosition: json['spun_position'] as String?,
    rerollsUsed: (json['rerolls_used'] as num?)?.toInt() ?? 0,
    rosterSize: (json['roster_size'] as num?)?.toInt() ?? 11,
    championId: json['champion_id'] as String?,
    mode: json['mode'] as String? ?? 'present',
    turnStartedAt: json['turn_started_at'] == null
        ? null
        : DateTime.tryParse(json['turn_started_at'].toString()),
  );

  final String id;
  final String code;
  final String hostId;
  final RoomStatus status;
  final int maxPlayers;
  final int playerCount;
  final String formationId;
  final List<String> draftOrder;
  final int currentTurn;
  final int round;
  final int pickNumber;
  final DateTime? turnDeadline;
  final int? seed;
  final String? spunClubId;
  final String? spunPosition;
  final int rerollsUsed;
  final int rosterSize;
  final DateTime? turnStartedAt;
  final String? championId;
  final String mode;

  String get modeLabel => mode == 'legends' ? 'Legends Only' : 'Present Squads';

  bool get isLobby => status == RoomStatus.lobby;
  bool get isFull => playerCount >= maxPlayers;
}

class RoomMember {
  const RoomMember({
    required this.roomId,
    required this.userId,
    required this.displayName,
    required this.slot,
    required this.isReady,
    required this.joinedAt,
    required this.lastSeenAt,
    this.managerId,
    this.xiSelection,
    this.xiLocked = false,
  });

  factory RoomMember.fromJson(Map<String, dynamic> json) => RoomMember(
    roomId: json['room_id'] as String,
    userId: json['user_id'] as String,
    displayName: json['display_name'] as String? ?? 'Gaffer',
    slot: (json['slot'] as num).toInt(),
    isReady: json['is_ready'] as bool? ?? false,
    joinedAt:
        DateTime.tryParse(json['joined_at']?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    lastSeenAt:
        DateTime.tryParse(json['last_seen_at']?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    managerId: json['manager_id'] as String?,
    xiSelection: _xiSelectionFromJson(json['xi_selection']),
    xiLocked: json['xi_locked'] as bool? ?? false,
  );

  final String roomId;
  final String userId;
  final String displayName;
  final int slot;
  final bool isReady;
  final DateTime joinedAt;
  final DateTime lastSeenAt;
  final String? managerId;

  /// slotId → playerId chosen in the manager phase, if saved.
  final Map<String, String>? xiSelection;
  final bool xiLocked;

  bool get isOnline => DateTime.now().difference(lastSeenAt).inSeconds < 45;
}

Map<String, String>? _xiSelectionFromJson(Object? raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
  }
  return null;
}

/// One committed draft pick (table `public.picks`).
class DraftPick {
  const DraftPick({
    required this.id,
    required this.roomId,
    required this.userId,
    required this.playerId,
    required this.slotId,
    required this.clubSpun,
    required this.position,
    required this.round,
    required this.pickNumber,
  });

  factory DraftPick.fromJson(Map<String, dynamic> json) => DraftPick(
    id: json['id'] as String? ?? '',
    roomId: json['room_id'] as String,
    userId: json['user_id'] as String,
    playerId: json['player_id'] as String,
    slotId: json['slot_id'] as String,
    clubSpun: json['club_spun'] as String?,
    position: json['position'] as String,
    round: (json['round'] as num?)?.toInt() ?? 1,
    pickNumber: (json['pick_number'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String roomId;
  final String userId;
  final String playerId;
  final String slotId;
  final String? clubSpun;
  final String position;
  final int round;
  final int pickNumber;
}
