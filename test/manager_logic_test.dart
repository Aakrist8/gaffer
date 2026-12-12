import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/data/models/player.dart';
import 'package:gaffer/features/squad/chemistry.dart';
import 'package:gaffer/features/squad/formation.dart';
import 'package:gaffer/features/squad/manager_logic.dart';
import 'package:gaffer/features/squad/managers.dart';

Player _p(
  String id,
  String pos,
  int level, {
  String club = 'x',
  String nation = 'N1',
}) => Player(
  id: id,
  name: id,
  position: pos,
  altPositions: const [],
  clubId: club,
  nation: nation,
  era: '2000s',
  firstActiveYear: 2000,
  attributes: Attributes(
    pace: level,
    shooting: level,
    passing: level,
    dribbling: level,
    defending: level,
    physical: level,
  ),
  marketValueM: 10,
  isLegend: false,
);

Club _club(String id, String league) => Club(
  id: id,
  name: id.toUpperCase(),
  shortName: id.toUpperCase(),
  country: 'C',
  league: league,
  founded: 1900,
  tier: 1,
);

void main() {
  const formation = Formation.fourThreeThree;

  Map<String, Player> seedXi(String club, int level) => {
    for (final slot in formation.slots)
      slot.id: _p('s-${slot.id}', slot.position, level, club: club),
  };

  test('rating preset swaps in higher-rated legal bench players', () {
    final seed = seedXi('x', 70);
    final roster = [
      ...seed.values,
      _p('bench-gk', 'GK', 95, club: 'y'),
      _p('bench-st', 'ST', 96, club: 'y'),
    ];
    final clubs = {'x': _club('x', 'L1'), 'y': _club('y', 'L2')};

    final optimized = optimizeXi(
      formation: formation,
      roster: roster,
      clubsById: clubs,
      seedXi: seed,
      objective: XiObjective.rating,
    );

    expect(optimized.length, 11);
    expect(optimized['GK']?.id, 'bench-gk');
    expect(optimized['ST']?.id, 'bench-st');
    final chem = evaluateChemistry(
      formation: formation,
      xiBySlot: optimized,
      clubsById: clubs,
    );
    expect(chem.averageRating, greaterThan(70));
  });

  test('chemistry preset rejects high-rated strangers for linked players', () {
    final seed = seedXi('x', 80);
    // A 99-rated ST from an unrelated club must NOT displace the chain.
    final seedWithStar = {
      ...seed,
      'ST': _p('star', 'ST', 99, club: 'z', nation: 'N9'),
    };
    final roster = [
      ...seed.values,
      _p('star', 'ST', 99, club: 'z', nation: 'N9'),
    ];
    final clubs = {'x': _club('x', 'L1'), 'z': _club('z', 'L9')};

    final optimized = optimizeXi(
      formation: formation,
      roster: roster,
      clubsById: clubs,
      seedXi: seedWithStar,
      objective: XiObjective.chemistry,
    );

    final chem = evaluateChemistry(
      formation: formation,
      xiBySlot: optimized,
      clubsById: clubs,
    );
    expect(chem.total, 100);
  });

  test('projected preset never worsens projected strength', () {
    final seed = seedXi('x', 75);
    final roster = [
      ...seed.values,
      _p('b1', 'CB', 97, club: 'z', nation: 'N9'),
      _p('b2', 'CM', 97, club: 'z', nation: 'N9'),
      _p('b3', 'ST', 97, club: 'z', nation: 'N9'),
    ];
    final clubs = {'x': _club('x', 'L1'), 'z': _club('z', 'L9')};
    final manager = managerById('pep');

    final before = projectedOf(formation, seed, clubs, manager);
    final optimized = optimizeXi(
      formation: formation,
      roster: roster,
      clubsById: clubs,
      seedXi: seed,
      manager: manager,
      objective: XiObjective.projected,
    );
    final after = projectedOf(formation, optimized, clubs, manager);

    expect(after, greaterThanOrEqualTo(before));
    expect(optimized.values.map((p) => p.id).toSet().length, 11);
    for (final slot in formation.slots) {
      expect(
        optimized[slot.id]!.canPlay(slot.position),
        isTrue,
        reason: slot.id,
      );
    }
  });
}
