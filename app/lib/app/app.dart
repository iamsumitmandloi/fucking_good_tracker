import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/viewer/viewer_cubit.dart';
import 'deps.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class StartingAgainApp extends StatefulWidget {
  const StartingAgainApp({
    super.key,
    required this.deps,
    this.theme,
    this.initialLocation,
    this.extraRoutes = const [],
  });

  final AppDeps deps;

  /// Tests pass a theme without google_fonts.
  final ThemeData? theme;

  /// Null opens `/overview` at `>= 720` px or `/day` below (unless signed out).
  final String? initialLocation;

  final List<RouteBase> extraRoutes;

  @override
  State<StartingAgainApp> createState() => _StartingAgainAppState();
}

class _StartingAgainAppState extends State<StartingAgainApp> {
  late final AuthRefreshNotifier _authNotifier = AuthRefreshNotifier(
    widget.deps.auth,
  );
  bool _routerReady = false;
  late final GoRouter _router;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_routerReady) {
      _routerReady = true;
      final start =
          widget.initialLocation ??
          startLocation(MediaQuery.sizeOf(context).width);
      _router = buildRouter(
        auth: widget.deps.auth,
        refreshListenable: _authNotifier,
        initialLocation: start,
        extraRoutes: widget.extraRoutes,
      );
    }
  }

  @override
  void dispose() {
    if (_routerReady) _router.dispose();
    _authNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.deps;
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: d),
        RepositoryProvider.value(value: d.clock),
        RepositoryProvider.value(value: d.auth),
        RepositoryProvider.value(value: d.events),
        RepositoryProvider.value(value: d.commitments),
        RepositoryProvider.value(value: d.projects),
        RepositoryProvider.value(value: d.reflect),
        RepositoryProvider.value(value: d.settings),
        RepositoryProvider.value(value: d.mcpTokens),
      ],
      child: BlocProvider(
        create: (_) => ViewerCubit(
          events: d.events,
          settings: d.settings,
          commitments: d.commitments,
          projects: d.projects,
          reflect: d.reflect,
          clock: d.clock,
        ),
        child: MaterialApp.router(
          title: 'Starting Again',
          debugShowCheckedModeBanner: false,
          theme: widget.theme ?? buildTheme(),
          darkTheme: widget.theme ?? buildTheme(),
          themeMode: ThemeMode.dark,
          routerConfig: _router,
        ),
      ),
    );
  }
}
