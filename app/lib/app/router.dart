import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/firebase/auth_repository.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/viewer/day/day_screen.dart';
import '../features/viewer/insights/insights_screen.dart';
import '../features/viewer/money/money_view_screen.dart';
import '../features/viewer/trends/trends_screen.dart';
import '../features/viewer/week/week_view_screen.dart';
import 'theme/app_theme.dart';
import 'widgets/app_icon.dart';

const String defaultLocation = '/day';

typedef NavItem = (AppIcons icon, String label);

List<(String path, NavItem item, Widget Function(GoRouterState) screen)>
shellTabs() => [
  ('/day', (AppIcons.day, 'Day'), (_) => const DayScreen()),
  ('/week', (AppIcons.rows, 'Week'), (_) => const WeekViewScreen()),
  (
    '/trends',
    (AppIcons.trends, 'Trends'),
    (s) => TrendsScreen(sleep: s.uri.queryParameters['seg'] == 'sleep'),
  ),
  ('/money', (AppIcons.money, 'Money'), (_) => const MoneyViewScreen()),
  ('/insights', (AppIcons.insights, 'Insights'), (_) => const InsightsScreen()),
];

class AuthRefreshNotifier extends ChangeNotifier {
  AuthRefreshNotifier(AuthRepository auth) {
    _sub = auth.watchUser().listen((_) => notifyListeners());
  }

  late final StreamSubscription<AuthUser?> _sub;

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }
}

GoRouter buildRouter({
  required AuthRepository auth,
  Listenable? refreshListenable,
  String? initialLocation,
  List<RouteBase> extraRoutes = const [],
}) {
  final tabs = shellTabs();
  return GoRouter(
    initialLocation: initialLocation ?? defaultLocation,
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final signedIn = auth.currentUser != null;
      final onSignIn = state.matchedLocation == '/sign-in';
      if (!signedIn && !onSignIn) return '/sign-in';
      if (signedIn && onSignIn) return defaultLocation;
      return null;
    },
    routes: [
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            AppShell(shell: shell, items: [for (final t in tabs) t.$2]),
        branches: [
          for (final t in tabs)
            StatefulShellBranch(
              routes: [GoRoute(path: t.$1, builder: (_, s) => t.$3(s))],
            ),
        ],
      ),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      ...extraRoutes,
    ],
  );
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell, required this.items});

  final StatefulNavigationShell shell;
  final List<NavItem> items;

  void _select(int i) =>
      shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        if (!wide) {
          return Scaffold(
            body: shell,
            bottomNavigationBar: BottomNav(
              items: items,
              index: shell.currentIndex,
              onTap: _select,
            ),
          );
        }
        final c = context.colors;
        return Scaffold(
          body: Row(
            children: [
              _SideRail(
                items: items,
                index: shell.currentIndex,
                onTap: _select,
                onSettings: () => context.push('/settings'),
              ),
              VerticalDivider(width: 1, thickness: 1, color: c.border),
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: shell,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SideRail extends StatelessWidget {
  const _SideRail({
    required this.items,
    required this.index,
    required this.onTap,
    required this.onSettings,
  });

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 200,
      color: c.surface,
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text('Starting Again', style: context.text.h2),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < items.length; i++)
            _RailItem(
              icon: items[i].$1,
              label: items[i].$2,
              selected: i == index,
              onTap: () => onTap(i),
            ),
          const Spacer(),
          _RailItem(
            icon: AppIcons.settings,
            label: 'Settings',
            selected: false,
            onTap: onSettings,
          ),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final AppIcons icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.accent : c.textMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? c.surface2 : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              AppIcon(icon, size: 18, color: fg),
              const SizedBox(width: 10),
              Text(
                label,
                style: context.text.body.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BottomNav extends StatelessWidget {
  const BottomNav({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _NavButton(
                    icon: items[i].$1,
                    label: items[i].$2,
                    selected: i == index,
                    activeColor: c.accent,
                    inactiveColor: c.textDim,
                    textStyle: t.caption,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.inactiveColor,
    required this.textStyle,
    required this.onTap,
  });

  final AppIcons icon;
  final String label;
  final bool selected;
  final Color activeColor;
  final Color inactiveColor;
  final TextStyle textStyle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? activeColor : inactiveColor;
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AppIcon(icon, size: 20, color: color),
          const SizedBox(height: 3),
          Text(
            label,
            style: textStyle.copyWith(
              fontSize: 10.5,
              color: color,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
