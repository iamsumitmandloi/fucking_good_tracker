import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/common.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import 'viewer_page.dart';

String? periodDeltaText({
  required double? now,
  required double? prev,
  required PeriodKind kind,
  required String Function(double) format,
  String unit = '',
}) {
  final d = perDayDelta(now, prev);
  if (d == null) return null;
  final arrow = d.abs() < 0.05 ? '•' : (d > 0 ? '▲' : '▼');
  return '$arrow ${format(d.abs())}$unit vs last ${kind.name}';
}

class MetricKpiCard extends StatelessWidget {
  const MetricKpiCard({
    super.key,
    required this.label,
    required this.value,
    this.unit = '',
    this.dotColor,
    this.subline,
    this.bottom,
  });

  final String label;
  final String value;
  final String unit;
  final Color? dotColor;
  final String? subline;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return VCard(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small(context, size: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          value == dash
              ? Text(dash, style: context.text.statM)
              : unit.isEmpty
              ? Text(value, style: context.text.statM)
              : NumberWithUnit(
                  value,
                  unit,
                  style: context.text.statM,
                  unitSize: 12,
                ),
          if (subline != null && subline!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subline!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: small(context, dim: true, size: 11),
            ),
          ],
          if (bottom != null) ...[const SizedBox(height: 8), bottom!],
        ],
      ),
    );
  }
}

/// Four cards in 4 columns on desktop (>= 900 px) or 2×2 below.
class ResponsiveKpiRow extends StatelessWidget {
  const ResponsiveKpiRow({super.key, required this.cards});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: cards[i]),
              ],
            ],
          );
        }
        return Column(
          children: [
            for (var i = 0; i < cards.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 8),
              i + 1 < cards.length ? Pair(cards[i], cards[i + 1]) : cards[i],
            ],
          ],
        );
      },
    );
  }
}

/// Two panes side-by-side on wide screens (>= 900 px), stacked below.
class ResponsiveSplit extends StatelessWidget {
  const ResponsiveSplit({
    super.key,
    required this.left,
    required this.right,
    this.leftFlex = 1,
    this.rightFlex = 1,
  });

  final Widget left;
  final Widget right;
  final int leftFlex;
  final int rightFlex;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: leftFlex, child: left),
              const SizedBox(width: 10),
              Expanded(flex: rightFlex, child: right),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, const SizedBox(height: 10), right],
        );
      },
    );
  }
}

class MetricChips<T> extends StatelessWidget {
  const MetricChips({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<({T value, String label, String keyId})> items;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final item in items)
          Material(
            key: Key('metric-chip-${item.keyId}'),
            color: item.value == selected ? c.surface2 : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: item.value == selected ? c.accent : c.border,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onSelected(item.value),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.label,
                        style: context.text.caption.copyWith(
                          color: item.value == selected ? c.text : c.textMuted,
                          fontWeight: item.value == selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
