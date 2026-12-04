import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:jospar/features/kanban/presentation/screens/task_move_screen.dart';

class MoveTestApp extends StatefulWidget {
  const MoveTestApp({
    super.key,
    required this.home,
    this.theme,
    this.builder,
    this.debugShowCheckedModeBanner = false,
  });
  final Widget home;
  final ThemeData? theme;
  final TransitionBuilder? builder;
  final bool debugShowCheckedModeBanner;
  @override
  State<MoveTestApp> createState() => _MoveTestAppState();
}

class _MoveTestAppState extends State<MoveTestApp> {
  late final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => widget.home),
      taskMoveRoute(),
    ],
  );
  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    routerConfig: router,
    theme: widget.theme,
    builder: widget.builder,
    debugShowCheckedModeBanner: widget.debugShowCheckedModeBanner,
  );
}
