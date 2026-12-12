/// A named slot on the tactical pitch. Coordinates are normalised:
/// `x` runs left→right across the pitch, `y` runs top (attack) → bottom (GK).
class FormationSlot {
  const FormationSlot(this.id, this.position, this.x, this.y);

  final String id;
  final String position;
  final double x;
  final double y;
}

class Formation {
  const Formation({
    required this.id,
    required this.name,
    required this.slots,
    required this.links,
  });

  final String id;
  final String name;
  final List<FormationSlot> slots;

  /// Neighbour links drawn on the pitch and scored for chemistry.
  /// Each entry is a pair of slot ids.
  final List<(String, String)> links;

  FormationSlot? slotById(String id) {
    for (final slot in slots) {
      if (slot.id == id) return slot;
    }
    return null;
  }

  /// Slot ids linked to [slotId] (either direction).
  List<String> neighboursOf(String slotId) {
    final result = <String>[];
    for (final (a, b) in links) {
      if (a == slotId) result.add(b);
      if (b == slotId) result.add(a);
    }
    return result;
  }

  static const fourThreeThree = Formation(
    id: '433',
    name: '4-3-3',
    slots: [
      FormationSlot('GK', 'GK', 0.50, 0.875),
      FormationSlot('LB', 'LB', 0.16, 0.74),
      FormationSlot('LCB', 'CB', 0.38, 0.79),
      FormationSlot('RCB', 'CB', 0.62, 0.79),
      FormationSlot('RB', 'RB', 0.84, 0.74),
      FormationSlot('DM', 'CDM', 0.50, 0.56),
      FormationSlot('LCM', 'CM', 0.30, 0.47),
      FormationSlot('RCM', 'CM', 0.70, 0.47),
      FormationSlot('LW', 'LW', 0.16, 0.20),
      FormationSlot('ST', 'ST', 0.50, 0.13),
      FormationSlot('RW', 'RW', 0.84, 0.20),
    ],
    links: [
      ('GK', 'LCB'),
      ('GK', 'RCB'),
      ('LB', 'LCB'),
      ('LCB', 'RCB'),
      ('RCB', 'RB'),
      ('LB', 'LCM'),
      ('LCB', 'DM'),
      ('RCB', 'DM'),
      ('RB', 'RCM'),
      ('DM', 'LCM'),
      ('DM', 'RCM'),
      ('LCM', 'LW'),
      ('LW', 'ST'),
      ('ST', 'RW'),
      ('RCM', 'RW'),
    ],
  );

  static const fourFourTwo = Formation(
    id: '442',
    name: '4-4-2',
    slots: [
      FormationSlot('GK', 'GK', 0.50, 0.875),
      FormationSlot('LB', 'LB', 0.16, 0.74),
      FormationSlot('LCB', 'CB', 0.38, 0.79),
      FormationSlot('RCB', 'CB', 0.62, 0.79),
      FormationSlot('RB', 'RB', 0.84, 0.74),
      FormationSlot('LM', 'LW', 0.14, 0.42),
      FormationSlot('LCM', 'CM', 0.38, 0.50),
      FormationSlot('RCM', 'CM', 0.62, 0.50),
      FormationSlot('RM', 'RW', 0.86, 0.42),
      FormationSlot('LST', 'ST', 0.36, 0.15),
      FormationSlot('RST', 'ST', 0.64, 0.15),
    ],
    links: [
      ('GK', 'LCB'),
      ('GK', 'RCB'),
      ('LB', 'LCB'),
      ('LCB', 'RCB'),
      ('RCB', 'RB'),
      ('LB', 'LM'),
      ('LCB', 'LCM'),
      ('RCB', 'RCM'),
      ('RB', 'RM'),
      ('LM', 'LCM'),
      ('LCM', 'RCM'),
      ('RCM', 'RM'),
      ('LM', 'LST'),
      ('LCM', 'LST'),
      ('RCM', 'RST'),
      ('RM', 'RST'),
      ('LST', 'RST'),
    ],
  );

  static const threeFiveTwo = Formation(
    id: '352',
    name: '3-5-2',
    slots: [
      FormationSlot('GK', 'GK', 0.50, 0.875),
      FormationSlot('LCB', 'CB', 0.24, 0.77),
      FormationSlot('CCB', 'CB', 0.50, 0.80),
      FormationSlot('RCB', 'CB', 0.76, 0.77),
      FormationSlot('LWB', 'LB', 0.10, 0.48),
      FormationSlot('DM', 'CDM', 0.50, 0.58),
      FormationSlot('LCM', 'CM', 0.32, 0.44),
      FormationSlot('RCM', 'CM', 0.68, 0.44),
      FormationSlot('RWB', 'RB', 0.90, 0.48),
      FormationSlot('LST', 'ST', 0.36, 0.14),
      FormationSlot('RST', 'ST', 0.64, 0.14),
    ],
    links: [
      ('GK', 'LCB'),
      ('GK', 'CCB'),
      ('GK', 'RCB'),
      ('LCB', 'CCB'),
      ('CCB', 'RCB'),
      ('LCB', 'LWB'),
      ('LCB', 'LCM'),
      ('CCB', 'DM'),
      ('RCB', 'RWB'),
      ('RCB', 'RCM'),
      ('LWB', 'LCM'),
      ('DM', 'LCM'),
      ('DM', 'RCM'),
      ('LCM', 'RCM'),
      ('RCM', 'RWB'),
      ('LCM', 'LST'),
      ('RCM', 'RST'),
      ('LST', 'RST'),
    ],
  );

  static const values = [fourThreeThree, fourFourTwo, threeFiveTwo];

  static Formation byId(String id) =>
      values.firstWhere((f) => f.id == id, orElse: () => fourThreeThree);
}
