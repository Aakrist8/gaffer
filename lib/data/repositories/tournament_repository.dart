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
