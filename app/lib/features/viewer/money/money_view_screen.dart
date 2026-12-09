import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/metrics.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../../../domain/viewer/viewer_events.dart';
import '../viewer_cubit.dart';
import '../widgets/charts.dart';
import '../widgets/period_bar.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

const _channelNames = {
  'shop': 'Bought at a shop',
  'quick_commerce': 'Quick commerce',
  'food_delivery': 'Food delivery',
  'ride_app': 'Ride app',
  'online': 'Online order',
  'bill_pay': 'Bill pay',
};

const _placeNames = {'thane_room': 'Thane room', 'dewas_home': 'Dewas home'};

/// Money screen: period-aware day-to-day burn, Phase 3 views, and LazyPay.
class MoneyViewScreen extends StatelessWidget {
  const MoneyViewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final m = v.metrics;
    final prev = v.previous;
    final money = v.money;

    final fixedNmSum = (money.fixedTotal ?? 0) + (money.nonMonthlyTotal ?? 0);
    final hasFixedNm =
        money.fixedItems.isNotEmpty || money.nonMonthlyItems.isNotEmpty;

    final cards = [
      MetricKpiCard(
        dotColor: context.series.money,
        label: 'Day-to-day',
        value: rupees(m.burnAvg),
        unit: m.burnAvg == null ? '' : '/day',
        subline:
            periodDeltaText(
              now: m.burnAvg,
              prev: prev?.burnAvg,
              kind: v.period.kind,
              format: (x) => rupees(x),
            ) ??
            (m.dayToDayTotal == null
                ? 'Not logged'
                : '${rupees(m.dayToDayTotal)} in ${v.tracked.length} days'),
        bottom: UsualBand(
          range: v.usualBurn,
          value: m.burnAvg,
          unit: '',
          format: (x) => rupees(x),
          color: context.series.money,
        ),
      ),
      MetricKpiCard(
        dotColor: context.series.smoke,
        label: 'Vice cost',
        value: rupees(money.viceTotal),
        subline: money.viceTotal == null
            ? 'tobacco + alcohol'
            : 'tobacco ${rupees(money.tobacco)} + alcohol ${rupees(money.alcohol)}',
      ),
      MetricKpiCard(
        dotColor: context.colors.warn,
        label: 'Convenience cost',
        value: rupees(money.convenienceTotal),
        subline: 'rides, delivered meals, fees and tips',
      ),
      MetricKpiCard(
        dotColor: context.series.bus,
        label: 'Bills & one-offs',
        value: hasFixedNm ? rupees(fixedNmSum) : dash,
        subline: hasFixedNm
            ? 'fixed ${rupees(money.fixedTotal)} · non-monthly ${rupees(money.nonMonthlyTotal)}'
            : 'none in this period',
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Money', trailing: 'tracking only, no budget'),
        const PeriodBar(),
        ResponsiveKpiRow(cards: cards),
        ResponsiveSplit(
          left: _trendCard(context, s, v),
          right: _channelsCard(context, money),
        ),
        ResponsiveSplit(
          left: _travelCard(context, s, v),
          right: _ordersCard(context, v.orders),
        ),
        ResponsiveSplit(
          left: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _whereItWentCard(context, m),
              const SizedBox(height: 10),
              _fixedAndNonMonthlyCard(context, money),
            ],
          ),
          right: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _placesCard(context, money),
              const SizedBox(height: 10),
              _payLaterCard(context, m),
            ],
          ),
        ),
      ],
    );
  }

  Widget _trendCard(BuildContext context, ViewerState s, PeriodView v) {
    final m = v.metrics;
    final moneyCol = context.series.money;
    switch (v.period.kind) {
      case PeriodKind.week:
        final byDay = <String, double?>{
          for (var i = 0; i < m.days.length; i++) m.days[i]: m.dayToDay[i],
        };
        final days = v.period.days;
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Each day', note: 'day-to-day · band = usual'),
              const SizedBox(height: 8),
              if (m.dayToDayTotal == null)
                const NotLogged('No spend rows in this period.')
              else
                DailyBars(
                  days: days,
                  values: [for (final d in days) byDay[d]],
                  color: moneyCol,
                  usual: v.usualBurn,
                  format: rupeesCompact,
                ),
            ],
          ),
        );
      case PeriodKind.month:
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Each day', note: 'day-to-day · band = usual'),
              const SizedBox(height: 8),
              if (m.dayToDayTotal == null)
                const NotLogged('No spend rows in this period.')
              else
                DailyBars(
                  days: m.days,
                  values: m.dayToDay,
                  color: moneyCol,
                  usual: v.usualBurn,
                  format: rupeesCompact,
                ),
            ],
          ),
        );
      case PeriodKind.year:
        final months = s.yearMonths ?? const [];
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead(
                'Month by month',
                note: 'day-to-day vs bills and one-offs',
              ),
              const SizedBox(height: 8),
              MonthBars(
                values: [for (final wm in months) wm?.dayToDayTotal],
                secondaryValues: [for (final wm in months) wm?.oneOffTotal],
                color: moneyCol,
                secondaryColor: context.series.bus,
                format: rupeesCompact,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  LegendItem(
                    Swatch(moneyCol, width: 10, height: 8),
                    'Day-to-day',
                  ),
                  LegendItem(
                    Swatch(context.series.bus, width: 10, height: 8),
                    'Bills & one-offs',
                  ),
                ],
              ),
            ],
          ),
        );
    }
  }

  Widget _channelsCard(BuildContext context, MoneyPeriodBreakdown money) {
    final entries = money.byChannel.entries.toList();
    final max = entries.isEmpty ? 1.0 : entries.first.value;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead(
            'Ordered vs bought at a shop',
            note: 'day-to-day spending',
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            const NotLogged('Nothing logged in this period.')
          else
            for (final e in entries) ...[
              HorizontalBarRow(
                label: _channelNames[e.key] ?? SpendCat.name(e.key),
                value: e.value,
                max: max,
                color: e.key == 'shop'
                    ? context.series.food
                    : context.series.money,
              ),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }

  Widget _whereItWentCard(BuildContext context, WeekMetrics m) {
    final total = m.dayToDayTotal;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Where it went', note: 'day-to-day only'),
          const SizedBox(height: 8),
          if (m.categories.isEmpty || total == null || total == 0)
            const NotLogged('Nothing to split yet.')
          else ...[
            RankedBars(
              items: m.categories,
              total: total,
              color: context.series.money,
            ),
            Container(
              padding: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: context.colors.divider)),
              ),
              child: _topSentence(m.categories.first, total),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fixedAndNonMonthlyCard(
    BuildContext context,
    MoneyPeriodBreakdown money,
  ) {
    final items = [
      for (final x in money.fixedItems) ('fixed', x),
      for (final x in money.nonMonthlyItems) ('non-monthly', x),
    ]..sort((a, b) => b.$2.date.compareTo(a.$2.date));
    final c = context.colors;

    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead(
            'Fixed & non-monthly',
            note: 'plain list, never ranked against tea',
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            const NotLogged('No fixed or non-monthly bills in this period.')
          else
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) Divider(height: 10, color: c.divider),
              Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      dayShort(parseDate(items[i].$2.date)!),
                      style: small(context, dim: true, size: 11),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[i].$2.text.isEmpty
                              ? SpendCat.name(items[i].$2.category)
                              : items[i].$2.text,
                          style: context.text.caption.copyWith(color: c.text),
                        ),
                        Text(
                          items[i].$1,
                          style: small(context, dim: true, size: 10.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    rupees(items[i].$2.amount),
                    style: context.text.caption.copyWith(
                      color: c.textSoft,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  Widget _placesCard(BuildContext context, MoneyPeriodBreakdown money) {
    final max = math.max(
      math.max(
        money.byPlace['thane_room'] ?? 0,
        money.byPlace['dewas_home'] ?? 0,
      ),
      1.0,
    );
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Cost per place', note: 'housing and bills'),
          const SizedBox(height: 8),
          for (final key in const ['thane_room', 'dewas_home']) ...[
            HorizontalBarRow(
              label: _placeNames[key]!,
              value: money.byPlace[key],
              max: max,
              color: context.series.bus,
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _payLaterCard(BuildContext context, WeekMetrics m) {
    return VCard(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pay later · LazyPay',
                      style: small(context, size: 12),
                    ),
                    Text(
                      m.payLater == null
                          ? 'No pay-later charges in this period'
                          : [
                              if (m.payLaterMerchants.isNotEmpty)
                                m.payLaterMerchants.join(', '),
                              '${m.payLaterCount} ${m.payLaterCount == 1 ? 'charge' : 'charges'}',
                            ].join(' · '),
                      style: small(context, dim: true),
                    ),
                  ],
                ),
              ),
              Text(
                rupees(m.payLater),
                style: context.text.statS.copyWith(fontSize: 20),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Transfers are never counted as spend.',
            style: small(context, dim: true, size: 11),
          ),
        ],
      ),
    );
  }

  Widget _travelCard(BuildContext context, ViewerState s, PeriodView v) {
    final travel = v.travel;
    final total = travel.total;
    final splitMax = math.max(
      1.0,
      [
        travel.rideTotal ?? 0,
        travel.publicTotal ?? 0,
        travel.officeTotal ?? 0,
        travel.otherTotal ?? 0,
      ].reduce(math.max),
    );

    final Widget chart;
    if (v.period.kind == PeriodKind.year) {
      chart = MonthBars(
        values: s.yearDetails?.travelTotals ?? List<double?>.filled(12, null),
        color: context.series.bus,
        format: rupeesCompact,
      );
    } else {
      final days = v.period.kind == PeriodKind.week
          ? v.period.days
          : travel.days;
      final byDay = <String, double?>{
        for (var i = 0; i < travel.days.length; i++)
          travel.days[i]: travel.dailyTotals[i],
      };
      chart = DailyBars(
        days: days,
        values: [for (final d in days) byDay[d]],
        color: context.series.bus,
        format: rupeesCompact,
      );
    }

    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            'Travel spend',
            note: travel.tripCount == 0
                ? null
                : '${travel.tripCount} ${travel.tripCount == 1 ? 'trip' : 'trips'} · ${rupees(travel.perDayAvg)}/day',
          ),
          const SizedBox(height: 6),
          if (total == null)
            const NotLogged('No travel spend in this period.')
          else ...[
            Text(rupees(total), style: context.text.statM),
            const SizedBox(height: 8),
            chart,
            const SizedBox(height: 12),
            HorizontalBarRow(
              label: 'Ride apps, autos',
              value: travel.rideTotal,
              max: splitMax,
              color: context.series.bus,
            ),
            const SizedBox(height: 8),
            HorizontalBarRow(
              label: 'Bus, metro, train',
              value: travel.publicTotal,
              max: splitMax,
              color: context.series.bus,
            ),
            const SizedBox(height: 8),
            HorizontalBarRow(
              label: 'To or from office',
              value: travel.officeTotal,
              max: splitMax,
              color: context.colors.textSoft,
            ),
            const SizedBox(height: 8),
            HorizontalBarRow(
              label: 'Other trips',
              value: travel.otherTotal,
              max: splitMax,
              color: context.colors.textSoft,
            ),
            if (travel.rideAvg != null ||
                travel.publicAvg != null ||
                travel.guessedCount > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: context.colors.divider),
                  ),
                ),
                child: Sentence(
                  travel.rideAvg != null && travel.publicAvg != null
                      ? 'A ride averages ${rupees(travel.rideAvg)}; bus or metro ${rupees(travel.publicAvg)}.'
                      : (travel.rideAvg != null
                            ? 'Rides average ${rupees(travel.rideAvg)} a trip.'
                            : 'Bus or metro averages ${rupees(travel.publicAvg)} a trip.'),
                  travel.guessedCount > 0
                      ? 'Older untagged trips are guessed from label.'
                      : '',
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _ordersCard(BuildContext context, List<SpendOrder> orders) {
    final shown = orders.take(10).toList();
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            'Orders',
            note: orders.isEmpty
                ? null
                : '${orders.length} ${orders.length == 1 ? 'order' : 'orders'} · baskets on one line',
          ),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            const NotLogged('No orders in this period.')
          else ...[
            DividedColumn(
              children: [
                for (final o in shown)
                  PeriodListRow(
                    date: o.date,
                    title: o.time == null
                        ? o.merchant
                        : '${o.merchant} · ${o.time}',
                    subtitle: _orderSummary(o),
                    trailing: rupees(o.total),
                    trailingStrong: true,
                  ),
              ],
            ),
            if (orders.length > shown.length)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '+ ${orders.length - shown.length} more',
                  style: small(context, dim: true),
                ),
              ),
          ],
        ],
      ),
    );
  }

  String _orderSummary(SpendOrder o) {
    if (o.items.length == 1) {
      final it = o.items.first;
      return it.category == 'mixed' && it.label.isNotEmpty
          ? it.label
          : _shortOrderCat(it.category);
    }
    return o.items
        .map((it) => '${_shortOrderCat(it.category)} ${rupees(it.amount)}')
        .join(' · ');
  }

  String _shortOrderCat(String cat) {
    return switch (cat) {
      'tobacco' => 'tobacco',
      'alcohol' => 'alcohol',
      'mixed' => 'items not split',
      _ => cat.split('.').last.replaceAll('_', ' '),
    };
  }

  Widget _topSentence(CategoryTotal top, double total) {
    final pct = (top.amount / total * 100).round();
    final verb = top.name.endsWith('s') ? 'are' : 'is';
    final isBasket =
        top.category == 'mixed' || top.category == 'food.delivery_meal';
    final parts = <String>[
      if (top.orders > 1)
        '${top.orders} ${isBasket ? 'orders' : 'entries'}'
            '${top.weekend > 0 ? ', ${rupees(top.weekend)} of them on Sat–Sun' : ''}.',
      if (top.category == 'mixed') 'Some older baskets were not split by item.',
    ];
    return Sentence('${top.name} $verb $pct% of it.', parts.join(' '));
  }
}
