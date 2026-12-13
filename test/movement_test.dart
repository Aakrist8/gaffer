import 'package:flutter_test/flutter_test.dart';
import 'package:gaffer/data/models/player.dart';
import 'package:gaffer/features/tournament/live_pitch.dart';
import 'package:gaffer/features/tournament/movement.dart';

Player _p(String id, String pos, {int pace = 80, int physical = 80}) => Player(
  id: id,
  name: id,
  position: pos,
  altPositions: const [],
  clubId: 'x',
  nation: 'N',
  era: '2000s',
  firstActiveYear: 2000,
  attributes: Attributes(
    pace: pace,
    shooting: 80,
    passing: 80,
    dribbling: 80,
    defending: 80,
    physical: physical,
  ),
  marketValueM: 10,
  isLegend: false,
);

void main() {
  group('role behaviour', () {
    test('GK stays near his own goal even when ball is at far end', () {
      const base = Pt(0.125, 0.5);
      final pos = playerPositionAt(
        base: base,
        slotPos: 'GK',
        player: _p('gk', 'GK'),
        ball: const Pt(0.95, 0.5),
        nowMs: 5000,
        isTeam1: true,
        hasPossession: false,
        style: ManagerStyle.balanced,
      );
      expect(pos.x, lessThan(0.25));
    });

    test('high line pushes defenders up vs low line', () {
      const base = Pt(0.25, 0.4);
      final player = _p('cb', 'CB');
      Pt at(ManagerStyle s) => playerPositionAt(
        base: base,
        slotPos: 'CB',
        player: player,
        ball: const Pt(0.5, 0.5),
        nowMs: 5000,
        isTeam1: true,
        hasPossession: false,
        style: s,
      );
      const high = ManagerStyle(
        press: 0.5,
        tempo: 0.5,
        lineHeight: 0.8,
        width: 0,
      );
      const low = ManagerStyle(
        press: 0.5,
        tempo: 0.5,
        lineHeight: -0.8,
        width: 0,
      );
      expect(at(high).x, greaterThan(at(low).x));
    });

    test('pressing forward gets closer to ball carrier under high press', () {
      const base = Pt(0.78, 0.5);
      final player = _p('st', 'ST', physical: 90);
      Pt at(ManagerStyle s) => playerPositionAt(
        base: base,
        slotPos: 'ST',
        player: player,
        ball: const Pt(0.45, 0.5),
        nowMs: 3000,
        isTeam1: true,
        hasPossession: false,
        style: s,
      );
      const gegen = ManagerStyle(
        press: 0.95,
        tempo: 0.8,
        lineHeight: 0.5,
        width: 0.4,
      );
      const park = ManagerStyle(
        press: 0.1,
        tempo: 0.3,
        lineHeight: -0.65,
        width: 0,
      );
      expect((at(gegen).x - 0.45).abs(), lessThan((at(park).x - 0.45).abs()));
    });

    test('wide manager pushes fullback wider', () {
      const base = Pt(0.26, 0.16);
      final player = _p('lb', 'LB');
      Pt at(ManagerStyle s) => playerPositionAt(
        base: base,
        slotPos: 'LB',
        player: player,
        ball: base,
        nowMs: 5000,
        isTeam1: true,
        hasPossession: true,
        style: s,
      );
      const wide = ManagerStyle(
        press: 0.5,
        tempo: 0.5,
        lineHeight: 0,
        width: 0.9,
      );
      const narrow = ManagerStyle(
        press: 0.5,
        tempo: 0.5,
        lineHeight: 0,
        width: -0.5,
      );
      expect(at(wide).y, lessThan(at(narrow).y));
    });

    test('faster player covers more ground over time than slower', () {
      const base = Pt(0.5, 0.5);
      double travel(Player p, int from, int to) {
        final a = playerPositionAt(
          base: base,
          slotPos: 'CM',
          player: p,
          ball: base,
          nowMs: from,
          isTeam1: true,
          hasPossession: true,
          style: ManagerStyle.balanced,
        );
        final b = playerPositionAt(
          base: base,
          slotPos: 'CM',
          player: p,
          ball: base,
          nowMs: to,
          isTeam1: true,
          hasPossession: true,
          style: ManagerStyle.balanced,
        );
        return (b.x - a.x).abs() + (b.y - a.y).abs();
      }

      final fast = travel(_p('x', 'CM', pace: 97), 1000, 1700);
      final slow = travel(_p('x', 'CM', pace: 45), 1000, 1700);
      expect(fast, greaterThan(slow));
    });
  });

  group('styleForManagerId', () {
    test('known managers map, unknown defaults balanced', () {
      expect(styleForManagerId('mourinho').lineHeight, lessThan(0));
      expect(styleForManagerId('paisley').press, greaterThan(0.9));
      expect(styleForManagerId('nope'), ManagerStyle.balanced);
      expect(styleForManagerId(null), ManagerStyle.balanced);
    });
  });
}
