import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/data/models/match.dart';

void main() {
  group('GafferMatch.fromJson', () {
    test('parses pending match without result', () {
      final match = GafferMatch.fromJson(const {
        'id': 'm1',
        'room_id': 'r1',
        'round': 1,
        'match_number': 2,
        'team1_user_id': 'u1',
        'team2_user_id': 'u2',
        'status': 'pending',
        'score1': null,
        'score2': null,
        'winner_id': null,
        'result_json': null,
      });
      expect(match.isPending, isTrue);
      expect(match.result, isNull);
    });

    test('parses played match with pens, events, ratings, XI ids', () {
      final match = GafferMatch.fromJson(const {
        'id': 'm2',
        'room_id': 'r1',
        'round': 2,
        'match_number': 1,
        'team1_user_id': 'u1',
        'team2_user_id': 'u2',
        'status': 'played',
        'score1': 1,
        'score2': 1,
        'winner_id': 'u2',
        'result_json': {
          'engineVersion': '1.0.0',
          'team1': {'userId': 'u1', 'goals': 1, 'xg': 1.42},
          'team2': {'userId': 'u2', 'goals': 1, 'xg': 1.61},
          'winnerId': 'u2',
          'wentExtraTime': true,
          'pens': {'team1': 3, 'team2': 4, 'kicks': []},
          'events': [
            {
              'minute': 23,
              'type': 'goal',
              'teamUserId': 'u1',
              'playerId': 'p9',
              'assistId': 'p10',
            },
          ],
          'ratings': {'p9': 7.4, 'q1': 6.8},
          'motm': 'q1',
          'inputs': {
            'team1': {
              'xi': [
                {
                  'slotId': 'ST',
                  'player': {'id': 'p9'},
                },
              ],
            },
            'team2': {
              'xi': [
                {
                  'slotId': 'GK',
                  'player': {'id': 'q1'},
                },
              ],
            },
          },
        },
      });

      expect(match.isPlayed, isTrue);
      expect(match.result?.pens?.team2, 4);
      expect(match.result?.events.single.isGoal, isTrue);
      expect(match.result?.events.single.assistId, 'p10');
      expect(match.result?.ratings['p9'], 7.4);
      expect(match.result?.team1PlayerIds, ['p9']);
      expect(match.result?.team2PlayerIds, ['q1']);
      expect(match.result?.motm, 'q1');
    });
  });
}
