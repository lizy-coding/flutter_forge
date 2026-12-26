import 'package:a2ui_core/a2ui_core.dart' as a2ui;
import 'package:flutter_forge_app/modules/ui/genui_workbench/workbench_protocol.dart';
import 'package:flutter_forge_app/shared/learning/demo_panel.dart';
import 'package:dio/dio.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/genui_session.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/genui_workbench_page.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/workbench_source.dart';
import 'package:flutter_forge_app/shared/learning/learning_slider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:material_ui/material_ui.dart';

class _Forbidden extends ReplayWorkbenchSource {
  _Forbidden(this.isReplay);
  @override
  final bool isReplay;
  int calls = 0;
  @override
  Stream<String> generate(WorkbenchRequest request, CancelToken cancelToken) {
    calls++;
    throw StateError('Unexpected transport');
  }
}

ActionReceipt parameter(ExperimentPort port, String name, Object value) =>
    port.dispatch(
      ExperimentAction(port.target, 'setParameter', {
        'field': name,
        'value': value,
      }),
    );

void main() {
  testWidgets(
    'queued explanation cannot be submitted to a replacement source',
    (tester) async {
      final s = GenuiSession();
      addTearDown(s.dispose);
      await tester.runAsync(() => s.submit('松约束'));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GenuiWorkbenchPage(session: s)),
        ),
      );
      await tester.pumpAndSettle();
      final explain = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('解释当前结果'),
          matching: find.byWidgetPredicate((widget) => widget is FilledButton),
        ),
      );
      final next = _Forbidden(false);
      explain.onPressed!();
      s.setSource(next);
      await tester.pumpAndSettle();
      expect(next.calls, 0);
      expect(s.error, isNull);
      expect(s.records.where((r) => r.startsWith('事件')), isEmpty);
      final current = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('解释当前结果'),
          matching: find.byWidgetPredicate((widget) => widget is FilledButton),
        ),
      );
      current.onPressed!();
      s.reset();
      await tester.pumpAndSettle();
      expect(next.calls, 0);
      expect(s.records, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'changing source revokes previous controls on a retained surface',
    (tester) async {
      final s = GenuiSession();
      addTearDown(s.dispose);
      await tester.runAsync(() => s.submit('紧约束'));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GenuiWorkbenchPage(session: s)),
        ),
      );
      await tester.pumpAndSettle();
      LearningSlider slider() => tester.widget<LearningSlider>(
        find.byKey(const ValueKey('genui-parentWidth')),
      );
      final old = slider();
      final owner = s.dataModel;
      s.setSource(ReplayWorkbenchSource());
      await tester.pumpAndSettle();
      expect(s.dataModel, same(owner));
      old.onChanged!(90);
      expect(s.value('parentWidth'), 240);
      slider().onChanged!(150);
      await tester.pumpAndSettle();
      expect(s.actualWidth, 150);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('reopening the same surface revokes detached controls', (
    tester,
  ) async {
    final s = GenuiSession();
    addTearDown(s.dispose);
    await tester.runAsync(() => s.submit('紧约束'));
    Widget page() => MaterialApp(
      home: Scaffold(body: GenuiWorkbenchPage(session: s)),
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    final previous = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '松约束'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    previous.onSelected!(true);
    expect(s.value('tight'), isTrue);
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '松约束'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    expect(s.value('tight'), isFalse);
    expect(s.observationReady, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'rejected input preserves the demo until a valid manual change',
    () async {
      final s = GenuiSession();
      addTearDown(s.dispose);
      final port = s.attachPort();
      await s.submit('紧约束');
      s.observe(s.revision, 240, 60);
      final demo = port.startDemo();
      final target = port.target;
      expect(
        () => s.updateParameter('parentWidth', double.nan),
        throwsFormatException,
      );
      expect(port.running, isTrue);
      await s.submit('  ');
      await s.submit('约束');
      expect(port.running, isTrue);
      expect(port.target, target);
      s.updateParameter('requestedWidth', 160);
      await demo;
      expect(port.state, DemoState.stopped);
      s.observe(target.revision, 120, 60);
      expect(port.snapshot.observation, isNull);
      s.observe(s.revision, 160, 60);
      expect(port.snapshot.observation!.values['actualWidth'], 160);
    },
  );

  testWidgets('a detached slider cannot take over a recreated experiment', (
    tester,
  ) async {
    final s = GenuiSession();
    addTearDown(s.dispose);
    await tester.runAsync(() => s.submit('紧约束'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GenuiWorkbenchPage(session: s)),
      ),
    );
    await tester.pumpAndSettle();
    final old = tester.widget<LearningSlider>(
      find.byKey(const ValueKey('genui-parentWidth')),
    );
    s.reset();
    await tester.pumpAndSettle();
    await tester.runAsync(() => s.submit('紧约束'));
    await tester.pumpAndSettle();
    final port = tester.widget<DemoPanel>(find.byType(DemoPanel)).port;
    final demo = port.startDemo();
    expect(port.running, isTrue);
    old.onChangeStart!(240);
    old.onChanged!(90);
    expect(s.value('parentWidth'), 240);
    expect(port.running, isTrue);
    port.stopDemo();
    await demo;
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'invalid layout sizes cannot satisfy or corrupt an observation',
    () async {
      final session = GenuiSession();
      addTearDown(session.dispose);
      final port = session.attachPort();
      await session.submit('松约束');
      final revision = session.revision;
      for (final invalid in [double.nan, double.infinity, -1.0, 0.0]) {
        session.observe(revision, invalid, 60);
        session.observe(revision, 120, invalid);
      }
      expect(port.samples, isEmpty);
      expect(port.canStart, isFalse);
      final pending = port.waitForObservation(port.target);
      session.observe(revision, 120, 60);
      expect(await pending, ObservationResult.observed);
      session.observe(revision, 120, double.nan);
      expect(port.snapshot.observation!.values['actualHeight'], 60);
      expect(port.samples, hasLength(1));
      expect(port.canStart, isTrue);
    },
  );

  test(
    'G01 unavailable, non-replay and busy sessions cannot run a demo',
    () async {
      final s = GenuiSession();
      addTearDown(s.dispose);
      final port = s.attachPort();
      expect(parameter(port, 'tight', true).error, Rejection.notReady);
      await port.startDemo();
      expect(port.state, DemoState.idle);
      await s.submit('约束');
      s.observe(s.revision, 120, 60);
      final remote = _Forbidden(false);
      s.setSource(remote);
      await port.startDemo();
      expect(port.state, DemoState.idle);
      expect(remote.calls, 0);
      s.setSource(ReplayWorkbenchSource());
      final response = s.submit('换成紧约束');
      expect(s.busy, isTrue);
      expect(parameter(port, 'tight', false).error, Rejection.busy);
      await port.startDemo();
      await response;
      expect(port.results, isEmpty);
    },
  );

  test('G03 validated widths, types and closed action set', () async {
    final s = GenuiSession();
    addTearDown(s.dispose);
    await s.submit('约束');
    final p = s.attachPort();
    for (final width in [60, 300]) {
      expect(parameter(p, 'parentWidth', width).status, ActionStatus.applied);
    }
    final before = p.target;
    for (final invalid in [59, 301, double.nan, double.infinity, '120', true]) {
      expect(
        parameter(p, 'requestedWidth', invalid).error,
        Rejection.invalidArgs,
      );
    }
    expect(parameter(p, 'tight', 'false').error, Rejection.invalidArgs);
    expect(parameter(p, 'unknown', 60).error, Rejection.invalidArgs);
    expect(p.target, before);
    expect(s.value('parentWidth'), 300);
  });

  test(
    'G04 late frames, same-value user takeover and stale explanation',
    () async {
      final s = GenuiSession();
      addTearDown(s.dispose);
      await s.submit('紧约束');
      s.observe(s.revision, 240, 60);
      await s.submit('解释当前结果');
      final p = s.attachPort();
      final old = s.revision;
      final demo = p.startDemo();
      expect(s.value('tight'), false);
      expect(s.explanationStale, isTrue);
      s.observe(old, 240, 60);
      expect(p.snapshot.observation, isNull);
      s.updateParameter('tight', false);
      s.observe(s.revision, 120, 60);
      await demo;
      expect(p.state, DemoState.stopped);
      expect(p.results, isEmpty);
      expect(s.value('tight'), false);
      final again = p.startDemo();
      s.updateParameter('requestedWidth', 180);
      await again;
      expect(p.snapshot.observation, isNull);
      s.observe(s.revision - 1, 120, 60);
      expect(p.snapshot.observation, isNull);
      s.observe(s.revision, 180, 60);
      expect(p.snapshot.observation!.values['actualWidth'], 180);
    },
  );

  test('G05 reset and source change invalidate the old run', () async {
    final s = GenuiSession();
    addTearDown(s.dispose);
    final p = s.attachPort();
    await s.submit('紧约束');
    s.observe(s.revision, 240, 60);
    final old = p.startDemo();
    final key = p.target;
    s.reset();
    await old;
    expect(p.snapshot.available, isEmpty);
    expect(p.results, isEmpty);
    expect(p.trace, isEmpty);
    await s.submit('松约束');
    s.observe(key.revision, 999, 60);
    expect(p.snapshot.observation, isNull);
    s.observe(s.revision, 120, 60);
    final again = p.startDemo();
    s.setSource(_Forbidden(false));
    await again;
    expect(p.state, DemoState.stopped);
    expect(p.canStart, isFalse);
    expect(s.value('tight'), false);
  });

  test(
    'G05 delete/recreate and reattach reject old frames and closed writers',
    () async {
      final s = GenuiSession();
      addTearDown(s.dispose);
      await s.submit('紧约束');
      final old = s.attachPort();
      s.observe(s.revision, 240, 60);
      final demo = old.startDemo();
      final previous = s.revision;
      s.applyStreamMessage(
        a2ui.DeleteSurfaceMessage(surfaceId: workbenchSurfaceId),
      );
      await demo;
      expect(old.snapshot.available, isEmpty);
      await s.submit('松约束');
      s.observe(previous, 999, 60);
      expect(old.snapshot.observation, isNull);
      final waiting = old.waitForObservation(old.target);
      await old.close();
      expect(await waiting, ObservationResult.closed);
      final current = s.attachPort();
      expect(parameter(old, 'tight', true).error, Rejection.closed);
      expect(
        current
            .dispatch(
              ExperimentAction(old.target, 'setParameter', {
                'field': 'tight',
                'value': true,
              }),
            )
            .error,
        Rejection.wrongSession,
      );
      expect(s.value('tight'), false);
      expect(s.disposed, isFalse);
      expect(current.trace, isEmpty);
      s.observe(s.revision, 120, 60);
      expect(current.snapshot.observation!.values['actualWidth'], 120);
    },
  );

  testWidgets(
    'macOS AX resize keeps the input and preview during drag takeover',
    (tester) async {
      final s = GenuiSession();
      addTearDown(s.dispose);
      await tester.runAsync(() => s.submit('约束'));
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GenuiWorkbenchPage(session: s)),
        ),
      );
      await tester.pumpAndSettle();
      final field = tester.element(
        find.byKey(const ValueKey('genui-question')),
      );
      final slider = find.byKey(const ValueKey('genui-requestedWidth'));
      final original = tester.element(slider);
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      await tester.pumpAndSettle();
      expect(
        tester.element(find.byKey(const ValueKey('genui-question'))),
        same(field),
      );
      expect(tester.element(slider), same(original));
      final port = tester.widget<DemoPanel>(find.byType(DemoPanel)).port;
      final demo = port.startDemo();
      await tester.pump();
      await tester.dragFrom(
        tester.getTopLeft(slider) +
            Offset(tester.getSize(slider).width * 0.25, 24),
        const Offset(120, 0),
      );
      await tester.pumpAndSettle();
      await demo;
      expect(port.state, DemoState.stopped);
      expect(s.value('requestedWidth'), isNot(120));
      expect(s.value('tight'), false);
      expect(s.observationReady, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  for (final narrow in [false, true]) {
    testWidgets(
      'G02 U01 U02 RenderBox pair and real controls, narrow=$narrow',
      (tester) async {
        final size = narrow ? const Size(360, 640) : const Size(1280, 800);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final s = GenuiSession();
        addTearDown(s.dispose);
        await tester.runAsync(() => s.submit('约束'));
        final offline = _Forbidden(true);
        s.setSource(offline);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(narrow ? 1.5 : 1),
                ),
                child: GenuiWorkbenchPage(session: s),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(String label) async {
          final button = find.text(label);
          await tester.ensureVisible(button);
          await tester.pump();
          await tester.tap(button);
          // Settle only expansion. Advancing the clock through button ripples
          // can execute the very step whose intermediate state we are checking.
          if (label == '协作演示') {
            await tester.pumpAndSettle();
          } else {
            for (var i = 0; i < 4; i++) {
              await tester.pump(const Duration(milliseconds: 16));
            }
          }
        }

        void check(double width) {
          final port = tester.widget<DemoPanel>(find.byType(DemoPanel)).port;
          final box = find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == Colors.blue,
          );
          expect(tester.getSize(box), Size(width, 60));
          expect(port.snapshot.observation!.values, {
            'actualWidth': width,
            'actualHeight': 60,
          });
          expect(s.observationReady, isTrue);
          expect(s.actualWidth, closeTo(width, 0.01));
          expect(s.actualHeight, closeTo(60, 0.01));
          expect(
            find.textContaining('Flutter 实际尺寸：${width.toInt()} × 60'),
            findsOneWidget,
          );
        }

        await tap('协作演示');
        final port = tester.widget<DemoPanel>(find.byType(DemoPanel)).port;
        expect(
          parameter(port, 'tight', 'private-example-token').error,
          Rejection.invalidArgs,
        );
        await tester.pump();
        expect(port.trace.join(), isNot(contains('private-example-token')));
        expect(
          tester.binding.renderViews.first.debugSemantics!.toStringDeep(),
          isNot(contains('private-example-token')),
        );
        await tap('对比松紧');
        check(120);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        check(240);
        expect(find.textContaining('松约束 120 dp'), findsOneWidget);
        expect(find.textContaining('紧约束 240 dp'), findsOneWidget);
        s.updateParameter('parentWidth', 100);
        s.updateParameter('requestedWidth', 200);
        await tester.pumpAndSettle();
        expect(find.textContaining('已过期'), findsOneWidget);
        await tap('对比松紧');
        check(100);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        check(100);
        expect(find.textContaining('松约束 100 dp'), findsOneWidget);
        expect(find.textContaining('紧约束 100 dp'), findsOneWidget);
        await tap('对比松紧');
        final slider = tester.widget<LearningSlider>(
          find.byKey(const ValueKey('genui-parentWidth')),
        );
        slider.onChangeStart!(100);
        slider.onChanged!(210);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        check(200);
        expect(s.value('tight'), false);
        expect(find.text('已停止 · 手动接管'), findsOneWidget);
        expect(offline.calls, 0);
        await tap('对比松紧');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
        expect(s.disposed, isFalse);
        expect(s.value('tight'), false);
        expect(tester.takeException(), isNull);
        final reopened = s.attachPort();
        expect(reopened.trace, isEmpty);
        await reopened.close();
      },
    );
  }
}
