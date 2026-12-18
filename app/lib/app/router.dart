import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/firebase/auth_repository.dart';
import '../features/auth/sign_in_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/viewer/body/body_screen.dart';
import '../features/viewer/day/day_screen.dart';
import '../features/viewer/food/food_screen.dart';
import '../features/viewer/money/money_view_screen.dart';
import '../features/viewer/more/more_screen.dart';
import '../features/viewer/notes/notes_energy_screen.dart';
import '../features/viewer/overview/overview_screen.dart';
import '../features/viewer/reflect/reflect_details.dart';
import '../features/viewer/reflect/reflect_screen.dart';
import '../features/viewer/sleep/sleep_screen.dart';
import '../features/viewer/smoking/smoking_screen.dart';
import '../features/viewer/work/work_study_screen.dart';
import 'theme/app_theme.dart';
import 'widgets/app_icon.dart';

const String defaultLocation = '/day';

String startLocation(double logicalWidth) =>
    logicalWidth >= 720 ? '/overview' : '/day';

typedef NavItem = (AppIcons icon, String label);

List<(String path, NavItem item, Widget Function(GoRouterState) screen)>
shellTabs() => [
  ('/day', (AppIcons.day, 'Day'), (_) => const DayScreen()),
  ('/overview', (AppIcons.overview, 'Overview'), (_) => const OverviewScreen()),
  ('/smoking', (AppIcons.cigarette, 'Smoking'), (_) => const SmokingScreen()),
  ('/sleep', (AppIcons.sleep, 'Sleep'), (_) => const SleepScreen()),
  ('/food', (AppIcons.food, 'Food'), (_) => const FoodScreen()),
  ('/money', (AppIcons.money, 'Money'), (_) => const MoneyViewScreen()),
  ('/body', (AppIcons.body, 'Body'), (_) => const BodyScreen()),
  ('/work', (AppIcons.work, 'Work & study'), (_) => const WorkStudyScreen()),
  (
    '/notes',
    (AppIcons.notes, 'Notes & energy'),
    (_) => const NotesEnergyScreen(),
  ),
  ('/reflect', (AppIcons.reflect, 'Reflect'), (_) => const ReflectScreen()),
  ('/more', (AppIcons.more, 'More'), (_) => const MoreScreen()),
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
  final home = initialLocation ?? defaultLocation;
  return GoRouter(
    initialLocation: home,
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final signedIn = auth.currentUser != null;
      final onSignIn = state.matchedLocation == '/sign-in';
      if (!signedIn && !onSignIn) return '/sign-in';
      if (signedIn && onSignIn) return home;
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
      GoRoute(
        path: '/reflect/review/:id',
        builder: (_, s) => ReviewDetailScreen(
          reviewId: s.pathParameters['id']!,
          from: s.uri.queryParameters['from'] ?? 'reflect',
        ),
      ),
      GoRoute(
        path: '/reflect/yap/:id',
        builder: (_, s) => YapDetailScreen(
          journalId: s.pathParameters['id']!,
          from: s.uri.queryParameters['from'] ?? 'reflect',
        ),
      ),
      ...extraRoutes,
    ],
  );
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell, required this.items});

  final StatefulNavigationShell shell;
  final List<NavItem> items;

  static const _railIndices = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
  static const _bottomIndices = [0, 1, 2, 5, 10];

  void _select(int branchIndex) => shell.goBranch(
    branchIndex,
    initialLocation: branchIndex == shell.currentIndex,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        if (!wide) {
          final bottomPos = _bottomIndices.indexOf(shell.currentIndex);
          final highlighted = bottomPos >= 0 ? bottomPos : 4;
          return Scaffold(
            body: shell,
            bottomNavigationBar: BottomNav(
              items: [for (final idx in _bottomIndices) items[idx]],
              index: highlighted,
              onTap: (pos) => _select(_bottomIndices[pos]),
            ),
          );
        }
        final c = context.colors;
        return Scaffold(
          body: Row(
            children: [
              _SideRail(
                entries: [for (final idx in _railIndices) (idx, items[idx])],
                groupSplits: const {2, 7, 9},
                currentBranch: shell.currentIndex,
                onTap: _select,
                onSettings: () => context.push('/settings'),
              ),
              VerticalDivider(width: 1, thickness: 1, color: c.border),
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1280),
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
    required this.entries,
    required this.groupSplits,
    required this.currentBranch,
    required this.onTap,
    required this.onSettings,
  });

  final List<(int branch, NavItem item)> entries;
  final Set<int> groupSplits;
  final int currentBranch;
  final ValueChanged<int> onTap;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 200,
      color: c.surface,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final itemsColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                if (groupSplits.contains(i)) const SizedBox(height: 8),
                _RailItem(
                  icon: entries[i].$2.$1,
                  label: entries[i].$2.$2,
                  selected: entries[i].$1 == currentBranch,
                  onTap: () => onTap(entries[i].$1),
                ),
              ],
            ],
          );
          final compact = constraints.maxHeight < 560;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                child: Text('Starting Again', style: context.text.h2),
              ),
              const SizedBox(height: 6),
              if (compact)
                Expanded(child: SingleChildScrollView(child: itemsColumn))
              else ...[
                itemsColumn,
                const Spacer(),
              ],
              const SizedBox(height: 4),
              _RailItem(
                icon: AppIcons.settings,
                label: 'Settings',
                selected: false,
                onTap: onSettings,
              ),
            ],
          );
        },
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
    return InkWell(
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
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.body.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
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
