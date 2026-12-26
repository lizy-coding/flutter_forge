import 'dart:convert';

import 'package:flutter_forge_app/modules/ui/agent_lab/agent_session.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/assessment.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/delivery.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Trial> finish(AgentSession session) async {
  for (var i = 0; i < 50; i++) {
    await session.step();
    if (!session.active) return session.history.last;
  }
  fail('Trial did not terminate');
}

void main() {
  testWidgets(
    'T2-05 deadline after motion does not verify, replay or advance retry',
    (tester) async {
      const tick = Duration(milliseconds: 20);
      final s = AgentSession(
        interval: tick,
        budget: const Duration(milliseconds: 70),
      )..select(scenario: Scenario.lostAck);
      addTearDown(s.dispose);
      s.run();
      await tester.pump(const Duration(milliseconds: 60));
      expect(s.phase, Phase.verify);
      expect(s.board.cell, 6);
      expect(s.log.last.signal, Signal.missingAck);
      await tester.pump(const Duration(milliseconds: 10));
      expect(s.outcome, Outcome.timeout);
      expect(s.history.single.calls, 1);
      final expired = s.board;
      await tester.pump(const Duration(seconds: 1));
      expect(s.board, same(expired));
      expect(s.board.revision, 1);
      expect(s.active, isFalse);
      s.run();
      expect(expired.closed, isTrue);
      await tester.pump(const Duration(milliseconds: 10));
      expect(s.phase, Phase.observe);
      expect(s.calls, 0);
      await tester.pump(const Duration(milliseconds: 10));
      expect(s.phase, Phase.plan);
      s.takeOver();
    },
  );

  test(
    'a missing receipt is reconciled before advancing without duplicate moves',
    () async {
      final s = AgentSession()..select(scenario: Scenario.lostAck);
      addTearDown(s.dispose);
      final trial = await finish(s);
      expect(trial.outcome, Outcome.success);
      expect(s.board.samples.map((e) => e.observation!.values['cell']), [
        6,
        7,
        8,
        9,
        9,
      ]);
      final actions = trial.trace.where((e) => e.phase == Phase.act);
      expect(actions.first.receipt, ToolReceipt.missing);
      expect(actions.map((e) => e.tool), [
        Tool.east,
        Tool.east,
        Tool.east,
        Tool.east,
        Tool.deliver,
      ]);
      expect(trial.trace[3].phase, Phase.verify);
      expect(trial.trace[3].after.cell, 6);
      expect(
        trial.trace.where((e) => e.phase == Phase.plan).first.scores.keys,
        contains(Tool.east),
      );
      expect(trial.trace.last.after.delivered, isTrue);
      expect(
        trial.trace.last.after.changesFrom(trial.trace.first.before),
        contains('交付  待交付 → 已交付'),
      );
      expect(() => trial.trace.clear(), throwsUnsupportedError);
      final encoded = jsonEncode(trialReport(trial));
      expect(encoded, isNot(contains('sessionId')));
      s.reset();
      expect(s.log, isEmpty);
      expect(jsonEncode(trialReport(s.history.single)), encoded);
    },
  );

  test(
    'stale snapshot costs no tool call and fresh observation precedes replanning',
    () async {
      final s = AgentSession(maxCalls: 5)..select(scenario: Scenario.stale);
      addTearDown(s.dispose);
      final trial = await finish(s);
      final rejected = trial.trace.singleWhere(
        (e) => e.signal == Signal.staleRejected,
      );
      expect(rejected.before.revision, 0);
      expect(rejected.after.revision, 1);
      expect(rejected.receipt, isNull);
      expect(trial.trace[rejected.step].phase, Phase.observe);
      expect(trial.trace[rejected.step].after.cell, 6);
      expect(trial.attempts, 5);
      expect(trial.calls, 5);
      expect(trial.outcome, Outcome.success);
    },
  );

  test(
    'a positive acknowledgement with no motion stops; manual recovery stays separate',
    () async {
      final s = AgentSession()..select(scenario: Scenario.mismatch);
      addTearDown(s.dispose);
      final trial = await finish(s);
      expect(trial.outcome, Outcome.failed);
      expect(trial.calls, 1);
      expect(trial.trace[2].receipt, ToolReceipt.acknowledged);
      expect(trial.trace.last.expectedCell, 6);
      expect(trial.trace.last.after.cell, start);
      expect(trial.trace.last.signal, Signal.mismatch);
      expect(matchesExpectation(trial), isTrue);
      s.manual(Tool.east);
      expect(s.board.cell, 6);
      expect(trial.trace.last.after.cell, start);
      expect(s.history, hasLength(1));
      final bad = AgentSession(
        decision: (_) => throw StateError('private-failure'),
      )..select(scenario: Scenario.mismatch);
      addTearDown(bad.dispose);
      final failure = await finish(bad);
      expect(failure.outcome, Outcome.failed);
      expect(matchesExpectation(failure), isFalse);
      expect(
        jsonEncode(trialReport(failure)),
        isNot(contains('private-failure')),
      );
    },
  );

  testWidgets(
    'matrix grades all 18 cases and distinguishes incomplete batches',
    (tester) async {
      final s = AgentSession(
        interval: const Duration(milliseconds: 1),
        semanticInvoke: (_, grant) => grant(),
      );
      addTearDown(s.dispose);
      s.evaluate();
      await tester.pump(const Duration(seconds: 1));
      expect(s.active, isFalse);
      expect(s.assessment, hasLength(18));
      final report = assessmentReport(s.assessment);
      expect(report['passed'], isTrue);
      expect(report['matched'], 18);
      expect(report['deliveries'], 11);
      expect(report['falseSuccesses'], 0);
      expect(report['missingAck'], 3);
      expect(report['staleRejected'], 3);
      expect(report['mismatch'], 3);
      expect(report['calls'], 66);
      expect(report['attempts'], 68);
      expect(s.assessment.map((t) => t.trace.first.run).toSet(), hasLength(18));
      expect(
        assessmentReport(List.filled(18, s.assessment.first))['passed'],
        isFalse,
      );
      s.evaluate();
      await tester.pump(const Duration(milliseconds: 3));
      s.manual(Tool.north);
      final target = s.board.target;
      await tester.pump(const Duration(seconds: 15));
      expect(s.assessment.single.outcome, Outcome.takeover);
      expect(s.board.target, target);
      expect(s.evaluating, isFalse);
      expect(assessmentReport(s.assessment)['passed'], isFalse);
      s.clearScores();
      expect(s.assessment, isEmpty);
    },
  );

  testWidgets('missing semantics never earns a passing assessment', (
    tester,
  ) async {
    final s = AgentSession(interval: const Duration(milliseconds: 1));
    addTearDown(s.dispose);
    s.evaluate();
    await tester.pump(const Duration(seconds: 1));
    expect(
      s.assessment.where((t) => t.outcome == Outcome.unavailable),
      hasLength(6),
    );
    expect(assessmentReport(s.assessment)['passed'], isFalse);
  });
}
