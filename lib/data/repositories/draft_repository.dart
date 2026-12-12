import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase_bootstrap.dart';
import '../models/player.dart';
import '../models/room.dart';
import 'room_repository.dart';
import 'seed_repository.dart';

/// Server-side draft actions (migration 0002). The client animates the
/// roulette; the server decides the club and validates every pick.
class DraftRepository extends RoomRepository {
  DraftRepository(super.client);

  Future<Room> startTurn(String roomId, String slotId) async {
    final row = await client.rpc(
      'start_turn',
      params: {'p_room_id': roomId, 'p_slot_id': slotId},
    );
    return Room.fromJson(_roomMap(row));
  }

  Future<Room> rerollClub(String roomId) async {
    final row = await client.rpc('reroll_club', params: {'p_room_id': roomId});
    return Room.fromJson(_roomMap(row));
  }

  Future<Room> makePick({
    required String roomId,
    required String playerId,
    required String slotId,
  }) async {
    final row = await client.rpc(
      'make_pick',
      params: {
        'p_room_id': roomId,
        'p_player_id': playerId,
        'p_slot_id': slotId,
      },
    );
    return Room.fromJson(_roomMap(row));
  }

  Future<Room> autoPick(String roomId) async {
    final row = await client.rpc('auto_pick', params: {'p_room_id': roomId});
    return Room.fromJson(_roomMap(row));
  }

  Stream<List<DraftPick>> watchPicks(String roomId) => client
      .from('picks')
      .stream(primaryKey: ['id'])
      .eq('room_id', roomId)
      .order('pick_number')
      .map(
        (rows) =>
            rows.map(DraftPick.fromJson).toList()
              ..sort((a, b) => a.pickNumber.compareTo(b.pickNumber)),
      );

  /// Canonical pool from Postgres; falls back to the bundled seed when the
  /// database is unreachable or empty so previews keep working offline.
  Future<SeedData> fetchPool() async {
    try {
      final clubRows = await client
          .from('clubs')
          .select()
          .order('name')
          .limit(100);
      if (clubRows.isEmpty) return loadSeedData();

      final playerRows = await client.from('players').select().limit(1000);
      if (playerRows.isEmpty) return loadSeedData();

      final clubs = clubRows.map(Club.fromJson).toList();
      final players = playerRows.map(_playerFromRow).toList();
      return SeedData(clubs: clubs, players: players);
    } catch (_) {
      return loadSeedData();
    }
  }

  static Player _playerFromRow(Map<String, dynamic> row) {
    int attr(String key) => (row[key] as num).toInt();
    return Player(
      id: row['id'] as String,
      name: row['name'] as String,
      position: row['pos'] as String,
      altPositions: ((row['alt_pos'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      clubId: row['club_id'] as String,
      nation: row['nation'] as String,
      era: row['era'] as String,
      firstActiveYear: (row['first_active_year'] as num).toInt(),
      attributes: Attributes(
        pace: attr('pace'),
        shooting: attr('shooting'),
        passing: attr('passing'),
        dribbling: attr('dribbling'),
        defending: attr('defending'),
        physical: attr('physical'),
      ),
      marketValueM: (row['market_value_m'] as num).toDouble(),
      isLegend: row['is_legend'] as bool? ?? false,
    );
  }

  static Map<String, dynamic> _roomMap(Object? row) {
    if (row is Map<String, dynamic>) return row;
    if (row is Map) return row.map((k, v) => MapEntry(k.toString(), v));
    throw const FormatException('Unexpected RPC response');
  }
}

final draftRepositoryProvider = Provider<DraftRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) throw StateError('Supabase is not configured');
  return DraftRepository(client);
});

final draftPoolProvider = FutureProvider<SeedData>(
  (ref) => ref.watch(draftRepositoryProvider).fetchPool(),
);

final picksStreamProvider = StreamProvider.family<List<DraftPick>, String>((
  ref,
  roomId,
) {
  return ref.watch(draftRepositoryProvider).watchPicks(roomId);
});
