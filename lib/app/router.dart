import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/play/play_screen.dart';
import '../features/players/players_screen.dart';
import '../features/predict/predict_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/draft/draft_screen.dart';
import '../features/draft/order_wheel_screen.dart';
import '../features/rooms/create_room_screen.dart';
import '../features/rooms/join_room_screen.dart';
import '../features/rooms/lobby_screen.dart';
import '../features/squad/manager_screen.dart';
import '../features/tournament/match_detail_screen.dart';
import '../features/tournament/match_watch_screen.dart';
import '../features/tournament/tournament_screen.dart';
import '../features/squad/squad_screen.dart';
import 'shell.dart';

final GoRouter gafferRouter = GoRouter(
  initialLocation: '/play',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          AppShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/play',
              builder: (context, state) => const PlayScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/predict',
              builder: (context, state) => const PredictScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/players',
              builder: (context, state) => const PlayersScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/profile',
              builder: (context, state) => const ProfileScreen(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/rooms/create',
      builder: (context, state) => const CreateRoomScreen(),
    ),
    GoRoute(
      path: '/room/:roomId/tournament',
      builder: (context, state) =>
          TournamentScreen(roomId: state.pathParameters['roomId'] ?? ''),
    ),
    GoRoute(
      path: '/room/:roomId/watch/:matchId',
      builder: (context, state) => MatchWatchScreen(
        roomId: state.pathParameters['roomId'] ?? '',
        matchId: state.pathParameters['matchId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/room/:roomId/match/:matchId',
      builder: (context, state) => MatchDetailScreen(
        roomId: state.pathParameters['roomId'] ?? '',
        matchId: state.pathParameters['matchId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/room/:roomId/manager',
      builder: (context, state) =>
          ManagerScreen(roomId: state.pathParameters['roomId'] ?? ''),
    ),
    GoRoute(
      path: '/room/:roomId/squad',
      builder: (context, state) =>
          SquadScreen(roomId: state.pathParameters['roomId'] ?? ''),
    ),
    GoRoute(
      path: '/room/:roomId/wheel',
      builder: (context, state) =>
          OrderWheelScreen(roomId: state.pathParameters['roomId'] ?? ''),
    ),
    GoRoute(
      path: '/room/:roomId/draft',
      builder: (context, state) =>
          DraftScreen(roomId: state.pathParameters['roomId'] ?? ''),
    ),
    GoRoute(
      path: '/room/:roomId',
      builder: (context, state) =>
          LobbyScreen(roomId: state.pathParameters['roomId'] ?? ''),
    ),
    GoRoute(
      path: '/join/:code',
      builder: (context, state) =>
          JoinRoomScreen(code: state.pathParameters['code'] ?? ''),
    ),
  ],
  errorBuilder: (context, state) => Scaffold(
    appBar: AppBar(title: const Text('Not found')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text('No route for ${state.uri}', textAlign: TextAlign.center),
      ),
    ),
  ),
);
