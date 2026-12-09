import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/common.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../viewer_cubit.dart';
import '../widgets/period_bar.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

const _lateFoodColor = Color(0xFF0F6B4C);

/// Food screen: meals/snacks, late eating, teas/coffees, food spend & supplements.
class FoodScreen extends StatelessWidget {
  const FoodScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final food = v.food;

    final cards = [
      MetricKpiCard(
        dotColor: context.series.food,
        label: 'Meals and snacks',
        value: trimNum(food.mealsPerDay),
        unit: food.mealsPerDay == null ? '' : ' a day',
        subline: food.mealsTotal == 0 && food.snacksTotal == 0
            ? 'not logged yet'
            : '${trimNum(food.mealsTotal)} meals, ${trimNum(food.snacksTotal)} snacks',
      ),
      MetricKpiCard(
        label: 'Tea and coffee',
        value: trimNum(food.cupsPerDay),
        unit: food.cupsPerDay == null ? '' : ' cups/day',
        subline: food.teaTotal == 0 && food.coffeeTotal == 0
            ? 'not logged yet'
            : '${trimNum(food.teaTotal)} teas, ${trimNum(food.coffeeTotal)} ${food.coffeeTotal == 1 ? 'coffee' : 'coffees'}',
      ),
      MetricKpiCard(
        label: 'Late eating',
        value: v.tracked.isEmpty ? dash : '${food.lateDays.length}',
        unit: v.tracked.isEmpty ? '' : ' of ${v.tracked.length} days',
        subline: 'something eaten after 22:00',
      ),
      MetricKpiCard(
        dotColor: context.series.money,
        label: 'Food spend',
        value: rupees(food.spendTotal),
        subline: food.spendPerDay == null
            ? 'not logged'
            : '${rupees(food.spendPerDay)} a day',
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Food', trailing: 'simple version · no macros'),
        const PeriodBar(),
        ResponsiveKpiRow(cards: cards),
        ResponsiveSplit(
          left: _trendCard(context, s, v),
          right: _spendCard(context, food),
        ),
        ResponsiveSplit(
          left: _lateEatingCard(context, food),
          right: _supplementsCard(context, v, food),
        ),
      ],
    );
  }

  Widget _trendCard(BuildContext context, ViewerState s, PeriodView v) {
    final food = v.food;
    if (v.period.kind == PeriodKind.year) {
      return VCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CardHead(
              'Month by month',
              note: 'meals and snacks a day · — = not logged',
            ),
            const SizedBox(height: 8),
            MonthBars(
              values:
                  s.yearDetails?.foodMealsPerDay ??
                  List<double?>.filled(12, null),
              color: context.series.food,
            ),
          ],
        ),
      );
    }

    final days = v.period.kind == PeriodKind.week ? v.period.days : food.days;
    final byDay = <String, double?>{
      for (var i = 0; i < food.days.length; i++)
        food.days[i]: food.dailyMealsSnacks[i],
    };
    final lateDates = {for (final i in food.lateIndices) food.days[i]};
    final flagged = {
      for (var i = 0; i < days.length; i++)
        if (lateDates.contains(days[i])) i,
    };

    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead(
            'Each day',
            note: 'meals and snacks · darker = ate after 22:00',
          ),
          const SizedBox(height: 8),
          if (days.isEmpty || food.mealsPerDay == null)
            const NotLogged('No meals or snacks logged in this period.')
          else
            DailyBars(
              days: days,
              values: [for (final d in days) byDay[d]],
              color: context.series.food,
              flaggedIndices: flagged,
              flagColor: _lateFoodColor,
            ),
        ],
      ),
    );
  }

  Widget _spendCard(BuildContext context, FoodPeriodBreakdown food) {
    final total = food.spendTotal;
    final max = foodCategoryOrder.fold<double>(
      1.0,
      (m, k) =>
          (food.spendByCategory[k] ?? 0) > m ? food.spendByCategory[k]! : m,
    );

    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Where food money went', note: 'from spend rows'),
          const SizedBox(height: 8),
          if (total == null || total == 0)
            const NotLogged('No food spend in this period.')
          else ...[
            for (final k in foodCategoryOrder) ...[
              HorizontalBarRow(
                label: foodCategoryLabels[k] ?? k,
                value: food.spendByCategory[k],
                max: max,
                color: k == 'food.delivery_meal' || k == 'food.eating_out'
                    ? context.series.money
                    : context.series.food,
              ),
              const SizedBox(height: 8),
            ],
            if (food.cookedByOthersPct != null)
              Container(
                padding: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: context.colors.divider),
                  ),
                ),
                child: Sentence(
                  '${food.cookedByOthersPct}% was cooked by someone else.',
                  'Delivered or eaten out.',
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _lateEatingCard(BuildContext context, FoodPeriodBreakdown food) {
    final shown = food.lateDays.take(8).toList();
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Late eating', note: 'after 22:00'),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            const NotLogged('No late eating logged in this period.')
          else ...[
            DividedColumn(
              children: [
                for (final d in shown)
                  PeriodListRow(
                    date: d.date,
                    title:
                        '${d.lateCount} ${d.lateCount == 1 ? 'time' : 'times'} after 22:00',
                    trailing: d.cigs == null
                        ? null
                        : '${trimNum(d.cigs)} cigs that day',
                  ),
              ],
            ),
            if (food.lateDays.length > shown.length)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '+ ${food.lateDays.length - shown.length} more days',
                  style: small(context, dim: true),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _supplementsCard(
    BuildContext context,
    PeriodView v,
    FoodPeriodBreakdown food,
  ) {
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Supplements', note: 'days with at least one'),
          const SizedBox(height: 8),
          v.tracked.isEmpty
              ? Text(dash, style: context.text.statM)
              : NumberWithUnit(
                  '${food.supplementDays}',
                  ' of ${v.tracked.length} days',
                  style: context.text.statM,
                  unitSize: 13,
                ),
          const SizedBox(height: 8),
          Text(
            'Healthy or unhealthy labels and protein, carbs and fat come in a later phase.',
            style: small(context, dim: true, size: 12),
          ),
        ],
      ),
    );
  }
}
