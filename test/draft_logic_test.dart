import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/data/models/room.dart';
import 'package:gaffer/features/draft/draft_logic.dart';

void main() {
  group('snake order', () {
    test('3 players: forward then reversed rounds', () {
      const order = ['a', 'b', 'c'];
      final owners = [
        for (var pick = 0; pick < 9; pick++) ownerForPick(order, pick),
      ];
      expect(owners, ['a', 'b', 'c', 'c', 'b', 'a', 'a', 'b', 'c']);
    });

    test('2 players alternate pairs', () {
      const order = ['x', 'y'];
      final owners = [
        for (var pick = 0; pick < 6; pick++) ownerForPick(order, pick),
      ];
      expect(owners, ['x', 'y', 'y', 'x', 'x', 'y']);
    });

    test('round numbers are 1-based', () {
      expect(pickRound(0, 4), 1);
      expect(pickRound(4, 4), 2);
      expect(pickRound(43, 4), 11);
    });

    test('even rounds (0-based odd) are reversed', () {
      expect(isSnakeReversedRound(0, 4), isFalse);
      expect(isSnakeReversedRound(4, 4), isTrue);
      expect(isSnakeReversedRound(8, 4), isFalse);
    });

    test('empty order is safe', () {
      expect(ownerForPick(const [], 0), isNull);
      expect(pickRound(0, 0), 1);
    });
  });

  group('DraftPick.fromJson', () {
    test('parses migration 0002 shape', () {
      final pick = DraftPick.fromJson(const {
        'id': 'p1',
        'room_id': 'r',
        'user_id': 'u',
        'player_id': 'messi',
        'slot_id': 'RW',
        'club_spun': 'bar',
        'position': 'RW',
        'round': 2,
        'pick_number': 5,
      });
      expect(pick.playerId, 'messi');
      expect(pick.clubSpun, 'bar');
      expect(pick.pickNumber, 5);
    });
  });
}
