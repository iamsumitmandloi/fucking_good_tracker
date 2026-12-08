import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/features/viewer/viewer_cubit.dart';
import 'package:starting_again/features/viewer/widgets/period_bar.dart';

import '../support/test_harness.dart';

Future<TestAppHarness> _pumpBar(WidgetTester tester, {Size? size}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  final h = TestAppHarness.create(
    clock: FixedClock.ist(2026, 12, 7, 23),
    events: const [
      Event(id: 'e1', date: '2026-11-11', type: EventType.cigarette, qty: 3),
      Event(id: 'e2', date: '2026-12-07', type: EventType.cigarette, qty: 5),
    ],
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: testTheme(),
      home: BlocProvider(
        create: (_) => ViewerCubit(
          events: h.deps.events,
          settings: h.deps.settings,
          clock: h.deps.clock,
        ),
        child: const Scaffold(
          body: SafeArea(
            child: Padding(padding: EdgeInsets.all(16), child: PeriodBar()),
          ),
        ),
      ),
    ),
  );
  await h.settle(tester);
  return h;
}

void main() {
  testWidgets('PeriodBar renders labels, captions, steps and >=44px targets', (
    tester,
  ) async {
    final env = await _pumpBar(tester);

    expect(find.text('7 – 13 Dec'), findsOneWidget);
    expect(find.text('1 of 7 days so far'), findsOneWidget);

    for (final k in const [
      Key('period-kind-week'),
      Key('period-kind-month'),
      Key('period-kind-year'),
      Key('period-prev'),
      Key('period-next'),
    ]) {
      final sz = tester.getSize(find.byKey(k));
      expect(sz.width >= 44 && sz.height >= 44, isTrue, reason: '$k size $sz');
    }

    final nextBtn = tester.widget<IconButton>(
      find.byKey(const Key('period-next')),
    );
    expect(nextBtn.onPressed, isNull);

    await tester.tap(find.byKey(const Key('period-kind-month')));
    await tester.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('7 of 31 days so far'), findsOneWidget);

    await tester.tap(find.byKey(const Key('period-prev')));
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);

    await tester.tap(find.byKey(const Key('period-kind-week')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const Key('period-prev')));
      await tester.pumpAndSettle();
    }
    expect(find.text('5 days, tracking began Wed 11 Nov'), findsOneWidget);

    await env.dispose(tester);
  });

  testWidgets('PeriodBar does not overflow at 320px width', (tester) async {
    final env = await _pumpBar(tester, size: const Size(320, 640));
    expect(find.text('7 – 13 Dec'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await env.dispose(tester);
  });
}
