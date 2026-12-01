import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:zeroboard/app/app_shell.dart';
import 'package:zeroboard/features/notes/presentation/note_editor_screen.dart';
import 'package:zeroboard/features/notes/presentation/notes_screen.dart';
import 'package:zeroboard/features/projects/presentation/project_detail_screen.dart';
import 'package:zeroboard/features/projects/presentation/projects_screen.dart';
import 'package:zeroboard/features/settings/presentation/settings_screen.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// The single app router. Project identity travels in the path.
final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/projects',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/projects',
              builder: (_, _) => const ProjectsScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/notes', builder: (_, _) => const NotesScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const SettingsScreen(),
            ),
          ]),
        ],
      ),
      GoRoute(
        path: '/notes/:id',
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            NoteEditorScreen(noteId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/project/:id',
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            ProjectDetailScreen(projectId: state.pathParameters['id']!),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
