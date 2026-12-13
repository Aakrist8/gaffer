import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/features/squad/formation.dart';
import 'package:gaffer/features/tournament/live_pitch.dart';

void main() {
  group('landscapePos', () {
    test('team1 attacks right: own GK near left goal', () {
      final gk = Formation.fourThreeThree.slotById('GK')!;
      final pos = landscapePos(gk, attackingRight: true);
      expect(pos.x, closeTo(0.125, 1e-9));
      expect(pos.y, closeTo(0.5, 1e-9));
    });

    test('team2 attacks left: own GK near right goal', () {
      final gk = Formation.fourThreeThree.slotById('GK')!;
      final pos = landscapePos(gk, attackingRight: false);
      expect(pos.x, closeTo(0.875, 1e-9));
    });

    test('team1 striker sits near the right goal', () {
      final st = Formation.fourThreeThree.slotById('ST')!;
      final pos = landscapePos(st, attackingRight: true);
      expect(pos.x, closeTo(0.87, 1e-9));
    });

    test('left-back mirrors to bottom-left area for team1', () {
      final lb = Formation.fourThreeThree.slotById('LB')!;
      final pos = landscapePos(lb, attackingRight: true);
      expect(pos.x, closeTo(0.26, 1e-9));
      expect(pos.y, closeTo(0.16, 1e-9));
    });
  });

  test('fnv1a32 is deterministic', () {
    expect(fnv1a32('gaffer'), fnv1a32('gaffer'));
    expect(fnv1a32('gaffer'), isNot(fnv1a32('gaffer2')));
  });

  group('kickoffSpot', () {
    test('team1 players all stay in own (left) half', () {
      const st = Pt(0.87, 0.5);
      const gk = Pt(0.125, 0.5);
      expect(kickoffSpot(st, true).x, lessThan(0.5));
      expect(kickoffSpot(gk, true).x, lessThan(kickoffSpot(st, true).x));
      expect(kickoffSpot(st, true).x, closeTo(0.4785, 1e-9));
    });

    test('team2 players all stay in own (right) half', () {
      const st = Pt(0.13, 0.5);
      const gk = Pt(0.875, 0.5);
      expect(kickoffSpot(st, false).x, greaterThan(0.5));
      expect(kickoffSpot(gk, false).x, greaterThan(kickoffSpot(st, false).x));
    });

    test('kickoff minutes: start, half-time, ET, after goals', () {
      expect(isKickoffMinute(0, const []), isTrue);
      expect(isKickoffMinute(45, const []), isTrue);
      expect(isKickoffMinute(120, const []), isTrue);
      expect(isKickoffMinute(49, const [48]), isTrue);
      expect(isKickoffMinute(48, const [48]), isFalse);
      expect(isKickoffMinute(46, const []), isFalse);
    });
  });

  group('idleBallPosition', () {
    const spots = [
      Pt(0.15, 0.3),
      Pt(0.3, 0.65),
      Pt(0.45, 0.35),
      Pt(0.55, 0.7),
      Pt(0.68, 0.25),
      Pt(0.82, 0.55),
      Pt(0.9, 0.45),
    ];

    test('deterministic per seed', () {
      final a = idleBallPath(0, spots, seedKey: 'match-1');
      final b = idleBallPath(0, spots, seedKey: 'match-1');
      expect(a, b);
      expect(
        idleBallPosition(0.7, spots, seedKey: 'match-1'),
        idleBallPosition(0.7, spots, seedKey: 'match-1'),
      );
    });

    test('empty spots fall back to centre', () {
      expect(idleBallPosition(10, const []), const Pt(0.5, 0.5));
    });

    test('ball moves between minutes (not stuck at centre)', () {
      final a = idleBallPosition(0.2, spots, seedKey: 'match-1');
      final b = idleBallPosition(1.1, spots, seedKey: 'match-1');
      expect(a, isNot(b));
    });

    test('paths contain back passes and long switches across cycles', () {
      var hasBack = false;
      var hasSwitch = false;
      for (var cycle = 0; cycle < 30; cycle++) {
        final path = idleBallPath(cycle, spots, seedKey: 'match-1');
        for (var i = 0; i < path.length - 1; i++) {
          if (path[i + 1].x < path[i].x - 0.01) hasBack = true;
          if ((path[i + 1].y - path[i].y).abs() > 0.25) hasSwitch = true;
        }
      }
      expect(hasBack, isTrue, reason: 'expected a backward pass somewhere');
      expect(hasSwitch, isTrue, reason: 'expected a switch of play somewhere');
    });
  });
}
