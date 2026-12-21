import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/common.dart';
import '../../../core/clock.dart';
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
    this.badge,
    this.subline,
    this.bottom,
  });

  final String label;
  final String value;
  final String unit;
  final Color? dotColor;
  final String? badge;
  final String? subline;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
              if (badge != null && badge!.isNotEmpty) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    badge!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small(context, dim: true, size: 11).copyWith(
                      color: c.textDim,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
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

/// Label, horizontal proportional bar, and right-aligned value text.
class HorizontalBarRow extends StatelessWidget {
  const HorizontalBarRow({
    super.key,
    required this.label,
    required this.value,
    required this.max,
    required this.color,
    this.valueText,
  });

  final String label;
  final double? value;
  final double max;
  final Color color;
  final String? valueText;

  @override
  Widget build(BuildContext context) {
    final safeMax = max <= 0 ? 1.0 : max;
    return Row(
      children: [
        SizedBox(
          width: 116,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: small(context, size: 12),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              height: 8,
              color: context.series.missing,
              alignment: Alignment.centerLeft,
              child: value == null || value! <= 0
                  ? null
                  : FractionallySizedBox(
                      widthFactor: (value! / safeMax).clamp(0.03, 1.0),
                      child: Container(color: color),
                    ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 64,
          child: Text(
            valueText ?? rupees(value),
            textAlign: TextAlign.right,
            style: context.text.caption.copyWith(
              color: value == null
                  ? context.colors.textDim
                  : context.colors.textSoft,
            ),
          ),
        ),
      ],
    );
  }
}

/// Dated list row shared across Money, Food, Work & study, and Notes.
class PeriodListRow extends StatelessWidget {
  const PeriodListRow({
    super.key,
    required this.date,
    required this.title,
    this.subtitle,
    this.trailing,
    this.trailingStrong = false,
  });

  final String date;
  final String title;
  final String? subtitle;
  final String? trailing;
  final bool trailingStrong;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 56,
          child: Text(
            dayShort(parseDate(date)!),
            style: small(context, dim: true, size: 11),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.text.caption.copyWith(color: c.text)),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(subtitle!, style: small(context, dim: true, size: 11)),
            ],
          ),
        ),
        if (trailing != null && trailing!.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(
            trailing!,
            style: trailingStrong
                ? context.text.caption.copyWith(
                    color: c.textSoft,
                    fontWeight: FontWeight.w600,
                  )
                : small(context, dim: true, size: 11),
          ),
        ],
      ],
    );
  }
}

/// Renders [children] separated by thin horizontal dividers.
class DividedColumn extends StatelessWidget {
  const DividedColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final div = context.colors.divider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Divider(height: 10, color: div),
          children[i],
        ],
      ],
    );
  }
}
