import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/supabase_bootstrap.dart';
import '../models/match.dart';

/// Tournament reads + simulation triggers. Simulation itself happens
/// only inside the `simulate-match` Edge Function; this client triggers
/// it and reads stored results.
class TournamentRepository {
  const TournamentRepository(this._client);

  final SupabaseClient _client;

  Stream<List<GafferMatch>> watchMatches(String roomId) => _client
      .from('matches')
      .stream(primaryKey: ['id'])
      .eq('room_id', roomId)
      .map((rows) {
        final matches = rows.map(GafferMatch.fromJson).toList()
          ..sort((a, b) {
            final byRound = a.round.compareTo(b.round);
            return byRound != 0
                ? byRound
                : a.matchNumber.compareTo(b.matchNumber);
          });
        return matches;
      });

  Future<void> simulateMatch(String matchId) async {
    await _client.functions.invoke(
      'simulate-match',
      body: {'match_id': matchId},
    );
  }

  Future<bool> verifyMatch(String matchId) async {
    final res = await _client.functions.invoke(
      'simulate-match',
      body: {'match_id': matchId, 'action': 'verify'},
    );
    final data = res.data;
    if (data is Map) return data['verified'] == true;
    return false;
  }

  /// Penalties/ET are settled live by the SQL engine (migration 0007).
  Future<GafferMatch> startLive(String matchId) async {
    final row = await _client.rpc(
      'start_live_match',
      params: {'p_match_id': matchId},
    );
    return GafferMatch.fromJson(_asMap(row));
  }

  /// Advance exactly one game-minute at the broadcast pace
  /// (2 real seconds per game-minute, enforced server-side in
  /// migration 0008); throws with `too_early` if called ahead.
  Future<GafferMatch> advanceLive(String matchId) async {
    final row = await _client.rpc(
      'advance_live_minute_slow',
      params: {'p_match_id': matchId},
    );
    return GafferMatch.fromJson(_asMap(row));
  }

  Stream<List<MatchEvent>> watchEvents(String matchId) => _client
      .from('match_events')
      .stream(primaryKey: ['id'])
      .eq('match_id', matchId)
      .map(
        (rows) =>
            rows.map(MatchEvent.fromJson).toList()
              ..sort((a, b) => a.minute.compareTo(b.minute)),
      );

  static Map<String, dynamic> _asMap(Object? row) {
    if (row is Map<String, dynamic>) return row;
    if (row is Map) return row.map((k, v) => MapEntry(k.toString(), v));
    throw const FormatException('Unexpected RPC response');
  }
}

final tournamentRepositoryProvider = Provider<TournamentRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) throw StateError('Supabase is not configured');
  return TournamentRepository(client);
});

final matchesStreamProvider = StreamProvider.family<List<GafferMatch>, String>((
  ref,
  roomId,
) {
  return ref.watch(tournamentRepositoryProvider).watchMatches(roomId);
});

final matchEventsStreamProvider =
    StreamProvider.family<List<MatchEvent>, String>((ref, matchId) {
      return ref.watch(tournamentRepositoryProvider).watchEvents(matchId);
    });
