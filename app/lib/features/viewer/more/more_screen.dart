import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../widgets/viewer_page.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const items = [
      (AppIcons.reflect, 'Reflect', '/reflect'),
      (AppIcons.sleep, 'Sleep', '/sleep'),
      (AppIcons.food, 'Food', '/food'),
      (AppIcons.body, 'Body', '/body'),
      (AppIcons.work, 'Work & study', '/work'),
      (AppIcons.notes, 'Notes & energy', '/notes'),
      (AppIcons.settings, 'Settings', '/settings'),
    ];
    return ViewerPage(
      children: [
        const TitleRow(title: 'More'),
        VCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++)
                InkWell(
                  onTap: () => items[i].$3 == '/settings'
                      ? context.push('/settings')
                      : context.go(items[i].$3),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      border: i == 0
                          ? null
                          : Border(
                              top: BorderSide(color: context.colors.divider),
                            ),
                    ),
                    child: Row(
                      children: [
                        AppIcon(
                          items[i].$1,
                          size: 20,
                          color: context.colors.textMuted,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(items[i].$2, style: context.text.body),
                        ),
                        AppIcon(
                          AppIcons.chevron,
                          size: 16,
                          color: context.colors.textDim,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
