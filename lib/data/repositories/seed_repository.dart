import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/player.dart';

const _seedAsset = 'assets/data/seed.json';

class SeedData {
  const SeedData({required this.clubs, required this.players});

  final List<Club> clubs;
  final List<Player> players;

  Club? clubById(String id) {
    for (final club in clubs) {
      if (club.id == id) return club;
    }
    return null;
  }

  List<Player> playersOfClub(String clubId) =>
      players.where((p) => p.clubId == clubId).toList();

  /// Highest overall first — used for hero cards and auto-pick ordering.
  List<Player> bestPlayers([int? limit]) {
    final sorted = [...players]..sort((a, b) => b.overall.compareTo(a.overall));
    if (limit == null) return sorted;
    return sorted.take(limit).toList();
  }

  /// Best available XI per formation slot, for previews. Returns slot id →
  /// player, each player used at most once; a slot shows empty only if the
  /// pool has nobody who can play it (should not happen with 138 players).
  Map<String, Player> bestXiFor(Map<String, String> slotPositions) {
    final used = <String>{};
    final result = <String, Player>{};

    // Scarcer positions first so a rare slot (GK) is never starved by an
    // earlier greedy pick.
    final entries = slotPositions.entries.toList()
      ..sort((a, b) => _scarcity(a.value).compareTo(_scarcity(b.value)));

    for (final entry in entries) {
      final pool =
          players
              .where((p) => p.canPlay(entry.value) && !used.contains(p.id))
              .toList()
            ..sort((a, b) => b.overall.compareTo(a.overall));
      if (pool.isEmpty) continue;
      final pick = pool.first;
      used.add(pick.id);
      result[entry.key] = pick;
    }
    return result;
  }

  int _scarcity(String position) =>
      players.where((p) => p.canPlay(position)).length;
}

Future<SeedData> loadSeedData() async {
  final raw = await rootBundle.loadString(_seedAsset);
  final decoded = jsonDecode(raw) as Map<String, dynamic>;

  final clubs = (decoded['clubs'] as List)
      .map((e) => Club.fromJson(e as Map<String, dynamic>))
      .toList();
  final players = (decoded['players'] as List)
      .map((e) => Player.fromJson(e as Map<String, dynamic>))
      .toList();

  return SeedData(clubs: clubs, players: players);
}

final seedDataProvider = FutureProvider<SeedData>((ref) => loadSeedData());
