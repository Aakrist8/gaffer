import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/data/models/player.dart';

void main() {
  group('OverallWeights', () {
    test('weights sum to 1 for every supported position', () {
      for (final entry in OverallWeights.byPosition.entries) {
        final sum = entry.value.fold<double>(0, (a, b) => a + b);
        expect(sum, closeTo(1.0, 1e-9), reason: entry.key);
      }
    });

    test('elite striker rates above a solid one', () {
      const elite = Attributes(
        pace: 97,
        shooting: 93,
        passing: 84,
        dribbling: 94,
        defending: 36,
        physical: 80,
      );
      const solid = Attributes(
        pace: 80,
        shooting: 78,
        passing: 74,
        dribbling: 78,
        defending: 42,
        physical: 76,
      );

      expect(
        OverallWeights.overall('ST', elite),
        greaterThan(OverallWeights.overall('ST', solid)),
      );
      expect(OverallWeights.overall('ST', elite), greaterThanOrEqualTo(90));
    });

    test('goalkeeper rating is driven by defending, not shooting', () {
      const keeper = Attributes(
        pace: 45,
        shooting: 15,
        passing: 75,
        dribbling: 50,
        defending: 90,
        physical: 80,
      );

      expect(OverallWeights.overall('GK', keeper), greaterThanOrEqualTo(80));
    });
  });

  group('Player', () {
    test('parses seed JSON and derives overall', () {
      final player = Player.fromJson(const {
        'id': 'test-st',
        'name': 'Test Striker',
        'pos': 'ST',
        'alt': ['LW'],
        'club': 'bar',
        'nation': 'Testland',
        'era': '2020s',
        'year': 2020,
        'attrs': [92, 95, 82, 92, 35, 84],
        'value_m': 100,
        'legend': true,
      });

      expect(player.overall, greaterThanOrEqualTo(88));
      expect(player.isElite, isTrue);
      expect(player.canPlay('LW'), isTrue);
      expect(player.canPlay('GK'), isFalse);
    });
  });
}
