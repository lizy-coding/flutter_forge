import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../module_registry/app_platform_snapshot.dart';

/// Android back returns to the actual home page, including its live results.
void openLearningPage(
  BuildContext context,
  AppPlatformSnapshot platform,
  String path,
) {
  if (platform.hostFamily == AppHostFamily.mobile) {
    FocusScope.of(context).unfocus();
    unawaited(context.push<void>(path));
  } else {
    context.go(path);
  }
}

class NavigationSession {
  final pages = PageStorageBucket();
  String searchQuery = '';
  int searchRevision = 0;
  String quickOpenQuery = '';
  String? quickOpenOrigin;
  bool quickOpenVisible = false;
}

class NavigationSessionScope extends StatefulWidget {
  const NavigationSessionScope({super.key, required this.child});
  final Widget child;

  static NavigationSession? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SessionProvider>()?.session;

  @override
  State<NavigationSessionScope> createState() => _NavigationSessionScopeState();
}

class _NavigationSessionScopeState extends State<NavigationSessionScope> {
  final session = NavigationSession();

  @override
  Widget build(BuildContext context) =>
      _SessionProvider(session: session, child: widget.child);
}

class _SessionProvider extends InheritedWidget {
  const _SessionProvider({required this.session, required super.child});
  final NavigationSession session;

  @override
  bool updateShouldNotify(_SessionProvider oldWidget) => false;
}
