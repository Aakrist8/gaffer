import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/supabase_bootstrap.dart';
import '../models/room.dart';

/// All room mutations go through the SECURITY DEFINER RPCs in migration
/// 0001. The client never writes tables directly.
class RoomRepository {
  const RoomRepository(this._client);

  final SupabaseClient _client;

  SupabaseClient get client => _client;

  String? get currentUserId => _client.auth.currentUser?.id;

  Future<Room> createRoom({
    required int maxPlayers,
    required String formationId,
    required String displayName,
    String mode = 'present',
  }) async {
    final row = await _client.rpc(
      'create_room',
      params: {
        'p_max_players': maxPlayers,
        'p_formation_id': formationId,
        'p_display_name': displayName.trim(),
        'p_mode': mode,
      },
    );
    return Room.fromJson(_asMap(row));
  }

  Future<Room> joinRoom({
    required String code,
    required String displayName,
  }) async {
    final row = await _client.rpc(
      'join_room',
      params: {
        'p_code': code.trim().toUpperCase(),
        'p_display_name': displayName.trim(),
      },
    );
    return Room.fromJson(_asMap(row));
  }

  Future<void> leaveRoom(String roomId) =>
      _client.rpc('leave_room', params: {'p_room_id': roomId});

  Future<void> setReady(String roomId, bool ready) =>
      _client.rpc('set_ready', params: {'p_room_id': roomId, 'p_ready': ready});

  Future<void> setManager(String roomId, String? managerId) => _client.rpc(
    'set_manager',
    params: {'p_room_id': roomId, 'p_manager_id': managerId},
  );

  Future<void> setXi({
    required String roomId,
    required Map<String, String> xiBySlot,
    required bool lock,
  }) => _client.rpc(
    'set_xi',
    params: {'p_room_id': roomId, 'p_xi': xiBySlot, 'p_lock': lock},
  );

  Future<Room> startTournament(String roomId) async {
    final row = await _client.rpc(
      'start_tournament',
      params: {'p_room_id': roomId},
    );
    if (row is Map) {
      return Room.fromJson(row.map((k, v) => MapEntry(k.toString(), v)));
    }
    throw const FormatException('Unexpected RPC response');
  }

  Future<void> heartbeat(String roomId) =>
      _client.rpc('heartbeat', params: {'p_room_id': roomId});

  Future<Room> startDraft(String roomId) async {
    final row = await _client.rpc('start_draft', params: {'p_room_id': roomId});
    return Room.fromJson(_asMap(row));
  }

  Stream<Room?> watchRoom(String roomId) => _client
      .from('rooms')
      .stream(primaryKey: ['id'])
      .eq('id', roomId)
      .limit(1)
      .map((rows) => rows.isEmpty ? null : Room.fromJson(rows.first));

  Stream<List<RoomMember>> watchMembers(String roomId) => _client
      .from('room_members')
      .stream(primaryKey: ['room_id', 'user_id'])
      .eq('room_id', roomId)
      .map(
        (rows) =>
            rows.map(RoomMember.fromJson).toList()
              ..sort((a, b) => a.slot.compareTo(b.slot)),
      );

  static Map<String, dynamic> _asMap(Object? row) {
    if (row is Map<String, dynamic>) return row;
    if (row is Map) return row.map((k, v) => MapEntry(k.toString(), v));
    throw const FormatException('Unexpected RPC response');
  }
}

final roomRepositoryProvider = Provider<RoomRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) {
    throw StateError('Supabase is not configured');
  }
  return RoomRepository(client);
});

final roomStreamProvider = StreamProvider.family<Room?, String>((ref, roomId) {
  return ref.watch(roomRepositoryProvider).watchRoom(roomId);
});

final roomMembersStreamProvider =
    StreamProvider.family<List<RoomMember>, String>((ref, roomId) {
      return ref.watch(roomRepositoryProvider).watchMembers(roomId);
    });

/// Maps Postgres RPC error codes (migration 0001) to plain language.
String friendlyRoomError(Object error) {
  final message = error.toString();
  if (message.contains('room_not_found')) {
    return 'No room with that code. Check it and try again.';
  }
  if (message.contains('room_full')) {
    return 'That room is full.';
  }
  if (message.contains('room_already_started') ||
      message.contains('already_started')) {
    return 'That draft has already started.';
  }
  if (message.contains('waiting_for_ready')) {
    return 'Waiting for everyone to tap Ready.';
  }
  if (message.contains('need_at_least_2_players')) {
    return 'You need at least 2 players to start.';
  }
  if (message.contains('only_host_can_start')) {
    return 'Only the host can start the draft.';
  }
  if (message.contains('invalid_player_count')) {
    return 'Pick between 2 and 10 players.';
  }
  if (message.contains('mode_pool_too_small')) {
    return 'Not enough players in this mode for that many friends.';
  }
  if (message.contains('wrong_mode')) {
    return 'That player is not in this game mode.';
  }
  if (message.contains('invalid_mode')) {
    return 'Choose Present Squads or Legends Only.';
  }
  if (message.contains('turn_not_expired')) {
    return 'That turn has not timed out yet.';
  }
  if (message.contains('not_your_turn')) {
    return 'It is not your turn.';
  }
  if (message.contains('turn_expired')) {
    return 'Time expired — that turn went to auto-pick.';
  }
  if (message.contains('wrong_club')) {
    return 'That player is not at the spun club.';
  }
  if (message.contains('wrong_position') || message.contains('slot_mismatch')) {
    return 'That slot needs a different position.';
  }
  if (message.contains('player_taken')) {
    return 'Someone already drafted that player.';
  }
  if (message.contains('slot_filled')) {
    return 'That slot is already filled.';
  }
  if (message.contains('already_spun')) {
    return 'Club already spun for this turn.';
  }
  if (message.contains('no_rerolls_left')) {
    return 'No rerolls left this turn.';
  }
  if (message.contains('spin_first')) {
    return 'Spin a club first.';
  }
  if (message.contains('no_club_available') ||
      message.contains('no_player_available') ||
      message.contains('no_other_club') ||
      message.contains('no_open_slot')) {
    return 'No legal pick is available right now.';
  }
  if (message.contains('draft_not_in_progress')) {
    return 'The draft is not running yet.';
  }
  if (message.contains('waiting_for_locks')) {
    return 'Waiting for everyone to lock their XI.';
  }
  if (message.contains('manager_phase_over')) {
    return 'The manager phase has ended.';
  }
  if (message.contains('player_not_drafted')) {
    return 'That player is not in your squad.';
  }
  if (message.contains('invalid_xi') || message.contains('invalid_slot')) {
    return 'That XI is not valid — check every slot is filled legally.';
  }
  if (message.contains('not_signed_in')) {
    return 'Your guest session expired. Restart the app.';
  }
  if (message.contains('does not exist') || message.contains('schema cache')) {
    return 'Database migration 0001 has not been applied yet.';
  }
  return 'Something went wrong. Try again in a moment.';
}
