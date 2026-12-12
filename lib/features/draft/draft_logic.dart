// Pure snake-draft maths used for display. The server computes the same
// sequence in `_turn_owner` (migration 0002a); this mirror exists so the
// UI can label whose turn it is without a round-trip. Display only —
// the server remains authoritative.

/// 1-based round containing [pickNumber] (0-based overall pick index).
int pickRound(int pickNumber, int playerCount) =>
    playerCount == 0 ? 1 : pickNumber ~/ playerCount + 1;

/// Index into the draft order that owns pick [pickNumber] under snake
/// order: forwards in odd rounds, reversed in even rounds.
int ownerIndexForPick(int pickNumber, int playerCount) {
  if (playerCount <= 0) return 0;
  final roundIndex = pickNumber ~/ playerCount; // 0-based
  final idxInRound = pickNumber % playerCount;
  return roundIndex.isEven ? idxInRound : playerCount - 1 - idxInRound;
}

/// User id owning pick [pickNumber], or null for an empty order.
String? ownerForPick(List<String> draftOrder, int pickNumber) {
  if (draftOrder.isEmpty) return null;
  return draftOrder[ownerIndexForPick(pickNumber, draftOrder.length)];
}

bool isSnakeReversedRound(int pickNumber, int playerCount) {
  if (playerCount <= 0) return false;
  return (pickNumber ~/ playerCount).isOdd;
}
