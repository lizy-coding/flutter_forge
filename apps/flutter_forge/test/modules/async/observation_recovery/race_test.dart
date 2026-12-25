import 'dart:math';

import 'package:flutter_forge_app/modules/async/observation_recovery/race.dart';
import 'package:flutter_forge_app/modules/async/observation_recovery/race_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_agent_core/forge_agent_core.dart';

void main() {
  group('同一连接的查询与推送', () {
    test('接收序列完全相同，固定优先级各错一次', () {
      const histories = RaceHistory.values;
      final inputs = histories.map((h) => h.observe(RaceEvidence.arrival));
      expect(inputs.toSet(), hasLength(1));
      expect(inputs.first.push.locked, isFalse);
      expect(inputs.first.reply.locked, isTrue);
      expect(compareSamples(inputs.first), RaceDecision.unverified);
      expect(
        histories.where((h) => h.latest == RaceDecision.reply),
        hasLength(1),
      );
      expect(
        histories.where((h) => h.latest == RaceDecision.push),
        hasLength(1),
      );
    });
    for (final h in RaceHistory.values) {
      test('${h.name}：只在同域同周期修订严格有序时采用较新样本', () {
        for (final tier in RaceEvidence.values) {
          final result = compareSamples(h.observe(tier));
          expect(
            result,
            tier == RaceEvidence.ordered ? h.latest : RaceDecision.unverified,
            reason: tier.name,
          );
        }
      });
    }
    test('单边缺失、同版异值和不同来源都不能用接收顺序打破平局', () {
      const a = Stamp('设备', 1, 4);
      for (final stamp in [
        null,
        a,
        const Stamp('网关', 1, 8),
        const Stamp('设备', 2, 9),
      ]) {
        expect(
          compareSamples((
            push: (locked: false, stamp: a),
            reply: (locked: true, stamp: stamp),
          )),
          RaceDecision.unverified,
        );
      }
    });
  });

  group('竞态演示会话', () {
    late RaceSession session;
    setUp(() => session = RaceSession(random: Random(13)));
    tearDown(() => session.close());
    ActionReceipt send(String name, [Fields args = const {}]) =>
        session.dispatch(ExperimentAction(session.target, name, args));
    test('两种历史均可达，作答前不揭晓，切换证据和重抽清理旧判断', () {
      final histories = <RaceHistory>{};
      expect(send('sample', {'index': 2}).error, Rejection.invalidArgs);
      expect(send('answer', {'choice': 'bogus'}).error, Rejection.invalidArgs);
      for (var i = 0; i < 2; i++) {
        send('sample', {'index': i});
        expect(session.revealed, isNull);
        expect(send('reveal').error, Rejection.notReady);
        expect(session.snapshot.observation!.values['push'], isNull);
        expect(session.snapshot.observation!.values['reply'], isNull);
        send('answer', {'choice': 'unverified'});
        send('reveal');
        final history = session.revealed!;
        histories.add(history);
        send('evidence', {'kind': 'ordered'});
        expect(session.revealed, isNull);
        expect(session.answer, isNull);
        expect(compareSamples(session.readings), history.latest);
      }
      expect(histories, RaceHistory.values.toSet());
      send('reset');
      expect(session.samples, hasLength(1));
      expect(session.evidence, RaceEvidence.arrival);
    });
    testWidgets('演示可完整执行，也允许手动接管而不被迟到步骤覆盖', (tester) async {
      final run = session.startDemo(interval: const Duration(milliseconds: 10));
      for (final _ in session.steps) {
        await tester.pump(const Duration(milliseconds: 11));
      }
      await run;
      expect(session.state, DemoState.completed);
      expect(session.revealed, isNotNull);
      expect(
        session.results.any((s) => s.parameters['evidence'] == 'ordered'),
        isTrue,
      );
      final next = session.startDemo();
      await tester.pump();
      send('evidence', {'kind': 'conflict'});
      await tester.pump(const Duration(seconds: 2));
      await next;
      expect(session.state, DemoState.stopped);
      expect(session.evidence, RaceEvidence.conflict);
      expect(session.revealed, isNull);
    });
  });
}
