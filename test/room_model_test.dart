import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/data/models/room.dart';

void main() {
  group('Room.fromJson', () {
    test('parses lobby room from migration 0001 shape', () {
      final room = Room.fromJson(const {
        'id': '3f2b1a90-0000-4000-8000-000000000001',
        'code': 'ABC123',
        'host_id': 'user-1',
        'status': 'lobby',
        'max_players': 6,
        'player_count': 2,
        'formation_id': '442',
        'draft_order': [],
        'current_turn': 0,
        'round': 1,
        'pick_number': 0,
        'turn_deadline': null,
        'seed': null,
      });

      expect(room.code, 'ABC123');
      expect(room.status, RoomStatus.lobby);
      expect(room.isLobby, isTrue);
      expect(room.isFull, isFalse);
      expect(room.maxPlayers, 6);
      expect(room.turnDeadline, isNull);
    });

    test('maps xi_ready wire value and parses draft fields', () {
      final room = Room.fromJson(const {
        'id': 'r',
        'code': 'XYZ789',
        'host_id': 'h',
        'status': 'xi_ready',
        'max_players': 2,
        'player_count': 2,
        'formation_id': '352',
        'draft_order': ['b', 'a'],
        'current_turn': 5,
        'round': 3,
        'pick_number': 21,
        'turn_deadline': '2026-12-12T10:00:45+00:00',
        'seed': 123456789,
      });

      expect(room.status, RoomStatus.xiReady);
      expect(room.draftOrder, ['b', 'a']);
      expect(room.seed, 123456789);
      expect(room.turnDeadline, isNotNull);
    });
  });

  group('RoomMember.fromJson', () {
    test('parses member and reports recent presence as online', () {
      final now = DateTime.now().subtract(const Duration(seconds: 5));
      final member = RoomMember.fromJson({
        'room_id': 'r',
        'user_id': 'u',
        'display_name': 'Alex',
        'slot': 0,
        'is_ready': true,
        'joined_at': '2026-12-12T09:00:00+00:00',
        'last_seen_at': now.toUtc().toIso8601String(),
      });

      expect(member.displayName, 'Alex');
      expect(member.isReady, isTrue);
      expect(member.isOnline, isTrue);
    });

    test('stale last_seen is offline', () {
      final member = RoomMember.fromJson({
        'room_id': 'r',
        'user_id': 'u',
        'display_name': 'Sam',
        'slot': 1,
        'is_ready': false,
        'joined_at': '2026-12-12T09:00:00+00:00',
        'last_seen_at': '2020-01-01T00:00:00+00:00',
      });

      expect(member.isOnline, isFalse);
    });
  });
}
