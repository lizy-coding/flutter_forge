import 'package:flutter/services.dart';
import 'package:flutter_battery/flutter_battery.dart';
import 'package:flutter_forge_app/modules/platform/battery_monitor/battery_session.dart';
import 'package:flutter_forge_app/modules/platform/battery_monitor/module_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _host = MethodChannel('forge.test/lifecycle');

Future<Map<String, dynamic>> _snapshot() async =>
    (await _host.invokeMapMethod<String, dynamic>('snapshot'))!;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android focus, visible pause and stopped host with a change listener', (
    tester,
  ) async {
    expect(
      const bool.fromEnvironment('FORGE_LIFECYCLE_TEST'),
      isTrue,
      reason:
          'Run the android-lifecycle catalog case with the opt-in debug fixture.',
    );
    // Inspect the existing page's session, never create a second consumer.
    BatterySession pageSession() {
      final builder = find.byWidgetPredicate(
        (w) => w is AnimatedBuilder && w.animation is BatterySession,
      );
      return tester.widget<AnimatedBuilder>(builder).animation
          as BatterySession;
    }

    final changes = <String>[];
    final clock = Stopwatch()..start();
    final observer = AppLifecycleListener(
      onStateChange: (state) {
        changes.add('${clock.elapsedMilliseconds}:${state.name}');
      },
    );
    addTearDown(observer.dispose);
    await tester.pumpWidget(const MaterialApp(home: BatteryMonitorEntry()));
    await tester.pumpAndSettle();
    final session = pageSession();
    for (
      var i = 0;
      i < 80 &&
          (session.loading ||
              session.observationState != BatteryObservationState.active);
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(session.mode, BatteryDeliveryMode.changes);
    expect(session.observationState, BatteryObservationState.active);
    var initial = await _snapshot();
    for (
      var i = 0;
      i < 50 &&
          (initial['focused'] != true ||
              binding.lifecycleState != AppLifecycleState.resumed);
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      initial = await _snapshot();
    }
    expect(initial['focused'], true);
    expect(binding.lifecycleState, AppLifecycleState.resumed);

    const manualHome = bool.fromEnvironment('FORGE_MANUAL_HOME');
    // The host operator changes the *emulator* battery while Home is visible.
    // The default case never depends on a particular charge or mutates it.
    const levelCheck = bool.fromEnvironment('FORGE_AVD_LEVEL_CHECK');
    if (levelCheck) {
      expect(manualHome, isTrue, reason: 'Level check requires Home controls');
      expect(session.level, isNotNull);
      expect(
        session.level,
        isNot(73),
        reason: 'Start with a different reading',
      );
    }

    Future<void> verifyLevel(int expected, String phase) async {
      final rendered = find.text('$expected%');
      for (var n = 0; n < 50; n++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (!session.loading &&
            session.level == expected &&
            rendered.evaluate().isNotEmpty) {
          break;
        }
      }
      debugPrint(
        'P2A $phase level=${session.level} events=${session.eventCount} '
        'rendered=${rendered.evaluate().length} observing=${session.observing}',
      );
      expect(session.level, expected, reason: phase);
      expect(rendered, findsOneWidget, reason: phase);
      expect(
        find.text('上次读取 · 未在监听'),
        session.observing ? findsNothing : findsOneWidget,
        reason: phase,
      );
    }

    Future<void> tapControl(String text) async {
      final button = find.text(text);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    Future<void> run(String kind, {bool stopped = false}) async {
      changes.clear();
      clock.reset();
      final count = session.eventCount;
      await _host.invokeMethod<void>('begin', kind);
      debugPrint(
        'P2A begin=$kind stopped=$stopped level=${session.level} events=$count',
      );
      final limit = kind == 'home' ? 30000 : 8000;
      Map<String, dynamic> data;
      List<String> events;
      var recovered = false;
      do {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        data = await _snapshot().timeout(const Duration(seconds: 3));
        events = (data['events'] as List).cast<String>();
        if (events.any((e) => e.endsWith(':focus-')) &&
            events.last.endsWith(':focus+') &&
            data['focused'] == true &&
            changes.isNotEmpty &&
            changes.last.endsWith(':resumed')) {
          recovered = true;
          break;
        }
      } while (clock.elapsedMilliseconds < limit);
      final native = events.map((e) => e.split(':').last).toList();
      final dart = changes.map((e) => e.split(':').last).toList();
      debugPrint(
        'P2A end=$kind native=$events flutter=$changes activitySame=${initial["activity"] == data["activity"]} engineSame=${initial["engine"] == data["engine"]} observing=${session.observing}',
      );
      expect(
        recovered,
        isTrue,
        reason:
            '$kind: no stable return in ${limit}ms; '
            'focus=${data["focused"]} native=$events flutter=$changes',
      );
      expect(data['activity'], initial['activity']);
      expect(data['engine'], initial['engine']);
      expect(native, containsAllInOrder(['focus-', 'focus+']));
      expect(native.contains('pause'), kind != 'dialog');
      final hidden = kind == 'opaque' || kind == 'home';
      expect(native.contains('stop'), hidden);
      if (hidden) {
        expect(
          native,
          containsAllInOrder(['pause', 'stop', 'start', 'resume']),
        );
      }
      if (kind == 'visible') {
        expect(native, containsAllInOrder(['pause', 'resume']));
      }
      expect(
        dart,
        hidden
            ? ['inactive', 'hidden', 'paused', 'hidden', 'inactive', 'resumed']
            : ['inactive', 'resumed'],
      );
      expect(pageSession(), same(session));
      expect(session.observing, !stopped);
      if (!stopped) {
        expect(session.observationState, BatteryObservationState.active);
      } else {
        expect(session.eventCount, count, reason: 'Delivery after manual stop');
      }
      expect(binding.lifecycleState, AppLifecycleState.resumed);
    }

    await run('dialog');
    await run('visible');
    await run('opaque');
    if (manualHome) await run('home');
    if (levelCheck) {
      await verifyLevel(73, 'active-return');
      expect(session.history.first.delivery, BatteryEventDelivery.change);
      expect(session.history.first.value?.level, 73);
    }
    await tapControl('停止监听');
    expect(session.closeResult?.status, BatteryStatus.closed);
    expect(find.text('会话：已停止'), findsOneWidget);
    expect(session.observing, isFalse);
    await run('opaque', stopped: true);
    if (manualHome) await run('home', stopped: true);
    if (levelCheck) {
      final stoppedCount = session.eventCount;
      await verifyLevel(73, 'stopped-return');
      await tapControl('刷新电池状态');
      await verifyLevel(46, 'manual-refresh');
      expect(session.eventCount, stoppedCount);
      expect(session.observing, isFalse);
      await tapControl('开始监听');
      for (var i = 0; i < 50 && session.eventCount == stoppedCount; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await verifyLevel(46, 'explicit-restart');
      expect(session.observationState, BatteryObservationState.active);
      expect(session.eventCount, greaterThan(stoppedCount));
      expect(session.history.first.delivery, BatteryEventDelivery.initial);
      expect(session.history.first.value?.level, 46);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
