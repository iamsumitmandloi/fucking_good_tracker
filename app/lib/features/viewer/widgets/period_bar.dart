import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/period.dart';
import '../viewer_cubit.dart';
import 'viewer_page.dart';

/// Shared segmented control with >= 44 px touch targets.
class SegmentedBar extends StatelessWidget {
  const SegmentedBar({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.itemKeys,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final List<Key>? itemKeys;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                selected: i == index,
                button: true,
                label: labels[i],
                child: ExcludeSemantics(
                  child: Material(
                    key: itemKeys != null ? itemKeys![i] : null,
                    color: i == index ? c.surface2 : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => onChanged(i),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              labels[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.caption.copyWith(
                                fontSize: 13,
                                fontWeight: i == index
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: i == index ? c.text : c.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Week / Month / Year switch + ‹ label › + period tracking caption.
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key});

  String _caption(ViewerState s) {
    final p = s.period;
    final view = s.view;
    if (s.firstDate == null || view == null) {
      return 'No events logged yet';
    }
    final first = s.firstDate!;
    final trackedCount = view.tracked.length;
    final total = p.days.length;
    final startedInside =
        p.start.compareTo(first) < 0 && p.end.compareTo(first) >= 0;
    if (p.kind == PeriodKind.week && startedInside) {
      return '$trackedCount days, tracking began ${dayHeader(parseDate(first)!)}';
    }
    if (!p.hasNext(s.today)) {
      return '$trackedCount of $total days so far';
    }
    if (startedInside) {
      return '$trackedCount days, tracking began ${dayHeader(parseDate(first)!)}';
    }
    if (p.kind == PeriodKind.year) {
      return '$trackedCount of $total days tracked';
    }
    return '$trackedCount days · ${view.metrics.daysLogged} logged';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded) return const SizedBox.shrink();
    final cubit = context.read<ViewerCubit>();
    final p = s.period;
    final first = s.firstDate ?? addDays(s.today, 1);
    final canPrev = p.hasPrev(first);
    final canNext = p.hasNext(s.today);
    final c = context.colors;

    final segmented = SegmentedBar(
      labels: const ['Week', 'Month', 'Year'],
      index: s.kind.index,
      itemKeys: const [
        Key('period-kind-week'),
        Key('period-kind-month'),
        Key('period-kind-year'),
      ],
      onChanged: (i) => cubit.setKind(PeriodKind.values[i]),
    );

    final stepper = Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const Key('period-prev'),
            tooltip: 'Previous period',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: canPrev ? () => cubit.step(-1) : null,
            icon: AppIcon(
              AppIcons.chevronLeft,
              size: 18,
              color: canPrev ? c.text : c.textDim.withValues(alpha: 0.4),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    p.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.text.label.copyWith(fontSize: 13.5),
                  ),
                  Text(
                    _caption(s),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: small(context, size: 11),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            key: const Key('period-next'),
            tooltip: 'Next period',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: canNext ? () => cubit.step(1) : null,
            icon: AppIcon(
              AppIcons.chevron,
              size: 18,
              color: canNext ? c.text : c.textDim.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 560) {
          return Row(
            children: [
              SizedBox(width: 240, child: segmented),
              const SizedBox(width: 12),
              Expanded(child: stepper),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [segmented, const SizedBox(height: 8), stepper],
        );
      },
    );
  }
}
