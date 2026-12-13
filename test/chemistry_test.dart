import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/app/theme.dart';
import 'package:gaffer/app/widgets/tactical_pitch.dart';
import 'package:gaffer/data/models/player.dart';
import 'package:gaffer/features/squad/chemistry.dart';
import 'package:gaffer/features/squad/formation.dart';
import 'package:gaffer/features/squad/managers.dart';

Player _p(
  String id,
  String pos, {
  List<String> alt = const [],
  String club = 'x',
  String nation = 'N1',
}) => Player(
  id: id,
  name: id,
  position: pos,
  altPositions: alt,
  clubId: club,
  nation: nation,
  era: '2000s',
  firstActiveYear: 2000,
  attributes: const Attributes(
    pace: 80,
    shooting: 80,
    passing: 80,
    dribbling: 80,
    defending: 80,
    physical: 80,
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
  group('linkBetween', () {
    final clubs = {
      'x': _club('x', 'L1'),
      'y': _club('y', 'L1'),
      'z': _club('z', 'L2'),
    };

    test('same club is club score 1.0', () {
      final r = linkBetween(_p('a', 'ST'), _p('b', 'ST'), clubs);
      expect(r.strength, LinkStrength.club);
      expect(r.score, 1.0);
    });

    test('same league + nation scores 0.75 and counts as strong (green)', () {
      final r = linkBetween(
        _p('a', 'ST', club: 'x'),
        _p('b', 'ST', club: 'y'),
        clubs,
      );
      expect(r.strength, LinkStrength.club);
      expect(r.score, 0.75);
    });

    test('same league only scores 0.5', () {
      final r = linkBetween(
        _p('a', 'ST', club: 'x'),
        _p('b', 'ST', club: 'y', nation: 'N2'),
        clubs,
      );
      expect(r.score, 0.5);
    });

    test('unrelated scores 0', () {
      final r = linkBetween(
        _p('a', 'ST', club: 'x'),
        _p('b', 'ST', club: 'z', nation: 'N2'),
        clubs,
      );
      expect(r.strength, LinkStrength.none);
      expect(r.score, 0.0);
    });
  });

  group('evaluateChemistry', () {
    final clubs = {'x': _club('x', 'L1')};

    Map<String, Player> perfectXi() => {
      for (final slot in Formation.fourThreeThree.slots)
        slot.id: _p('p-${slot.id}', slot.position),
    };

    test('perfect same-club primary XI = base 100, each chem 3.0', () {
      final chem = evaluateChemistry(
        formation: Formation.fourThreeThree,
        xiBySlot: perfectXi(),
        clubsById: clubs,
      );
      expect(chem.base, 100);
      expect(chem.players.every((p) => p.chem == 3.0), isTrue);
      expect(chem.managerBonus, 0);
      expect(chem.total, 100);
    });

    test('manager main-club bonus pushes total above 100 (capped pools)', () {
      final manager = managerById('pep')!;
      final xi = {
        for (final slot in Formation.fourThreeThree.slots)
          slot.id: _p('p-${slot.id}', slot.position, club: 'mci'),
      };
      final chem = evaluateChemistry(
        formation: Formation.fourThreeThree,
        xiBySlot: xi,
        clubsById: {'mci': _club('mci', 'Premier League')},
        manager: manager,
      );
      // 11 main-club players x2 = 22 -> capped at 8.
      expect(chem.managerBonus, 8);
      expect(chem.total, 108);
    });

    test('unrelated alt-position XI scores low', () {
      final manyClubs = {
        for (var i = 0; i < 11; i++) 'c$i': _club('c$i', 'L$i'),
      };
      final xi = <String, Player>{
        for (final (i, slot) in Formation.fourThreeThree.slots.indexed)
          slot.id: _p(
            'p-${slot.id}',
            'ST',
            alt: [slot.position],
            club: 'c$i',
            nation: 'N$i',
          ),
      };
      final chem = evaluateChemistry(
        formation: Formation.fourThreeThree,
        xiBySlot: xi,
        clubsById: manyClubs,
      );
      // Ten players are alt-position (0.5, no links -> chem 0.5); the ST
      // slot player is primary by construction (chem 1.0).
      for (final p in chem.players) {
        expect(p.chem, p.slotId == 'ST' ? 1.0 : 0.5, reason: p.slotId);
      }
      expect(chem.base, 18); // round((10*0.5 + 1.0)/33*100)
    });

    test('partial XI evaluates without crashing', () {
      final chem = evaluateChemistry(
        formation: Formation.fourThreeThree,
        xiBySlot: {'GK': _p('gk', 'GK'), 'ST': _p('st', 'ST')},
        clubsById: clubs,
      );
      expect(chem.players.length, 2);
      expect(chem.links, isEmpty);
    });
  });

  group('formation link graphs', () {
    test('every slot appears in links and graph is connected', () {
      for (final formation in Formation.values) {
        final seen = <String>{};
        for (final (a, b) in formation.links) {
          seen.add(a);
          seen.add(b);
        }
        expect(
          seen.length,
          formation.slots.length,
          reason: '${formation.name} has isolated slots',
        );

        // BFS from GK reaches all slots.
        final visited = <String>{'GK'};
        var frontier = ['GK'];
        while (frontier.isNotEmpty) {
          final next = <String>[];
          for (final id in frontier) {
            for (final n in formation.neighboursOf(id)) {
              if (visited.add(n)) next.add(n);
            }
          }
          frontier = next;
        }
        expect(visited.length, 11, reason: '${formation.name} disconnected');
      }
    });
  });

  group('managerBonusFor', () {
    test('nation-only pool caps at 3', () {
      final pep = managerById('pep')!;
      final players = [
        for (var i = 0; i < 6; i++)
          _p('p$i', 'ST', club: 'other$i', nation: 'Spain'),
      ];
      final bonus = managerBonusFor(players, pep, clubsById: const {});
      expect(bonus, 3);
    });

    test('null manager gives 0', () {
      expect(managerBonusFor([_p('a', 'ST')], null), 0);
    });
  });

  testWidgets('pitch paints chemistry links without throwing', (tester) async {
    const formation = Formation.fourThreeThree;
    final xi = {
      for (final slot in formation.slots)
        slot.id: _p('p-${slot.id}', slot.position),
    };
    final chem = evaluateChemistry(
      formation: formation,
      xiBySlot: xi,
      clubsById: {'x': _club('x', 'L1')},
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: gafferTheme,
        home: Scaffold(
          body: TacticalPitch(
            formation: formation,
            playersBySlot: xi,
            links: pitchLinksFor(chem),
            chemBySlot: {for (final p in chem.players) p.slotId: p.chem},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(TacticalPitch), findsOneWidget);
  });
}
