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

  group('idleBallPosition', () {
    const spots = [Pt(0.2, 0.5), Pt(0.5, 0.3), Pt(0.8, 0.6)];

    test('starts at first spot, reaches last at cycle midpoint', () {
      expect(idleBallPosition(0, spots), spots.first);
      expect(idleBallPosition(1.5, spots), spots.last);
      expect(idleBallPosition(3, spots), spots.first);
    });

    test('empty spots fall back to centre', () {
      expect(idleBallPosition(10, const []), const Pt(0.5, 0.5));
    });

    test('ball moves between minutes (not stuck at centre)', () {
      final a = idleBallPosition(0.4, spots);
      final b = idleBallPosition(0.9, spots);
      expect(a, isNot(b));
      expect(a.x, lessThan(b.x));
    });
  });
}
