import 'package:flutter_forge_app/modules/async/stream_event_replay/module_entry.dart';
import 'package:flutter_forge_app/modules/async/stream_event_replay/replay_scenario.dart';
import 'package:flutter_forge_app/modules/async/stream_event_replay/replay_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('switching scenarios isolates a new demo from old steps', (
    tester,
  ) async {
    final session = ReplaySession();
    addTearDown(session.close);
    final first = session.startDemo();
    await tester.pump();
    final stale = ExperimentAction(session.target, 'step');
    await tester.pump(const Duration(milliseconds: 400));
    session.dispatch(
      ExperimentAction(session.target, 'reset', {'scenario': 'reconnect'}),
    );
    final second = session.startDemo();
    await tester.pump();
    await first;
    expect(session.dispatch(stale).error, Rejection.staleRevision);
    await tester.pump(const Duration(milliseconds: 401));
    expect(session.running, isTrue);
    expect(session.timeline, isEmpty);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 801));
    }
    await second;
    expect(session.state, DemoState.completed);
    expect(
      session.timeline.map((row) => row.event),
      ReplayScenario.reconnect.events,
    );
    expect(session.results, hasLength(5));
    expect(session.snapshot.observation!.values['currentResult'], '新连接状态：运行中');
  });

  for (final scenario in ReplayScenario.values) {
    testWidgets('S01–03 ${scenario.name} manual, demo and mixed agree', (
      tester,
    ) async {
      final lesson = ReplaySession();
      addTearDown(lesson.close);
      ActionReceipt send(String name, [Fields args = const {}]) =>
          lesson.dispatch(ExperimentAction(lesson.target, name, args));
      send('reset', {'scenario': scenario.name});
      final expected = <Fields>[];
      for (var i = 0; i < 4; i++) {
        expect(send('step').status, ActionStatus.applied);
        expected.add(lesson.snapshot.observation!.values);
      }
      final current = scenario == ReplayScenario.search
          ? '搜索结果 B'
          : '新连接状态：运行中';
      final lateResult = scenario == ReplayScenario.search
          ? '搜索结果 A'
          : '旧连接状态：空闲';
      expect(expected[2]['currentResult'], current);
      expect(expected[2]['latestArrival'], current);
      expect(expected.last['currentResult'], current);
      expect(expected.last['latestArrival'], lateResult);
      expect(expected.last['generation'], 2);
      expect(expected.last['decision'], startsWith('丢弃'));
      expect(send('step').error, Rejection.finished);
      final full = lesson.startDemo();
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 801));
      }
      await full;
      expect(
        lesson.results.skip(1).map((s) => s.observation!.values),
        expected,
      );
      final mixed = lesson.startDemo();
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 801));
      }
      expect(lesson.timeline.length, 3);
      send('step');
      await tester.pump(const Duration(seconds: 3));
      await mixed;
      expect(lesson.state, DemoState.stopped);
      expect(lesson.snapshot.observation!.values, expected.last);
      expect(lesson.timeline.length, 4);
      final old = lesson.target;
      send('reset', {'scenario': 'search'});
      expect(lesson.target.revision, greaterThan(old.revision));
      expect(lesson.timeline, isEmpty);
      expect(
        lesson.snapshot.observation!.values.values.whereType<String>(),
        isEmpty,
      );
      expect(lesson.results, isEmpty);
    });
  }

  testWidgets(
    'U01 360dp panel stops on tap and never auto resumes on reentry',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Widget page() => const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.5),
            ),
            child: StreamEventReplayEntry(),
          ),
        ),
      );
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

      await tester.pumpWidget(page());
      await tap('协作演示');
      await tap('从头演示');
      await tap('停止演示');
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('已停止 · 手动接管'), findsOneWidget);
      await tap('下一事件');
      expect(find.text('事件时间线 1/4'), findsOneWidget);
      await tap('从头演示');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(page());
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('事件时间线 0/4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
