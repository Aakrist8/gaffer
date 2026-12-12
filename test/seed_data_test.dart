import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/data/repositories/seed_repository.dart';
import 'package:gaffer/features/squad/formation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled seed loads with balanced clubs', () async {
    final data = await loadSeedData();

    expect(data.clubs.length, 8);
    expect(data.players.length, 187);

    final ids = data.players.map((p) => p.id).toSet();
    expect(ids.length, data.players.length, reason: 'duplicate player ids');

    for (final club in data.clubs) {
      final pool = data.playersOfClub(club.id);
      expect(pool.length, greaterThanOrEqualTo(11), reason: club.id);
      // Every club must be draftable at every core position group.
      for (final pos in ['GK', 'CB', 'CM', 'ST']) {
        expect(
          pool.any((p) => p.canPlay(pos)),
          isTrue,
          reason: '${club.id} has no $pos',
        );
      }
    }
  });

  test('Messi and Ronaldo are rated identically', () async {
    final data = await loadSeedData();
    final messi = data.players.firstWhere((p) => p.id == 'messi');
    final ronaldo = data.players.firstWhere((p) => p.id == 'cristiano');

    expect(messi.overall, ronaldo.overall);
    expect(messi.overall, 92);
  });

  test('preview XI fills all 11 slots exactly once', () async {
    final data = await loadSeedData();

    const formation = Formation.fourThreeThree;
    final xi = data.bestXiFor({
      for (final slot in formation.slots) slot.id: slot.position,
    });

    expect(xi.length, 11);
    expect(xi.values.map((p) => p.id).toSet().length, 11);
    for (final slot in formation.slots) {
      expect(xi.containsKey(slot.id), isTrue, reason: slot.id);
    }
  });

  test('best XI respects formation slot positions', () async {
    final data = await loadSeedData();

    for (final formation in Formation.values) {
      final xi = data.bestXiFor({
        for (final slot in formation.slots) slot.id: slot.position,
      });
      expect(xi.length, 11, reason: formation.name);
      for (final slot in formation.slots) {
        expect(
          xi[slot.id]!.canPlay(slot.position),
          isTrue,
          reason: '${formation.name} ${slot.id}',
        );
      }
    }
  });
}
