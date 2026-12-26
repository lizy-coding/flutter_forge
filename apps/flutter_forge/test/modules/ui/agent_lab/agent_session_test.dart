import 'package:flutter_forge_app/modules/ui/agent_lab/agent_session.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/delivery.dart';
import 'package:flutter_forge_app/modules/ui/agent_lab/evaluation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_agent_core/forge_agent_core.dart';

Future<void> singleSteps(AgentSession s) async {
  for (var n = 0; n < 48; n++) {
    await s.step();
    if (!s.active) return;
  }
  fail('Did not stop');
}

void main() {
  testWidgets('a manual command cannot land on a replacement board', (
    tester,
  ) async {
    final s = AgentSession();
    addTearDown(s.dispose);
    s.run(compare: true);
    s.addListener(() {
      if (s.outcome == Outcome.takeover) s.run();
    });
    s.manual(Tool.east);
    expect(s.active, isTrue);
    expect(s.board.cell, start);
    expect(s.board.revision, 0);
    expect(s.phase, Phase.observe);
    expect(s.history.single.outcome, Outcome.takeover);
  });

  testWidgets('a replaced single step does not advance the new automatic run', (
    tester,
  ) async {
    final s = AgentSession();
    var replaced = false;
    s.addListener(() {
      if (replaced || !s.active) return;
      replaced = true;
      s.takeOver();
      s.run();
    });
    await s.step();
    expect(s.phase, Phase.observe);
    await tester.pump(s.interval);
    expect(s.phase, Phase.plan);
    s.dispose();
  });

  testWidgets('unavailable manual actions leave a comparison running', (
    tester,
  ) async {
    final s = AgentSession()..run(compare: true);
    s.manual(Tool.deliver);
    expect(s.comparing, isTrue);
    expect(s.history, isEmpty);
    s.manual(Tool.east);
    await tester.pump(const Duration(seconds: 15));
    expect(s.board.cell, start + 1);
    expect(s.history.single.outcome, Outcome.takeover);
    s.dispose();
  });

  testWidgets('a restart during notification schedules only the new run', (
    tester,
  ) async {
    const tick = Duration(milliseconds: 20);
    final session = AgentSession(interval: tick);
    addTearDown(session.dispose);
    var restarted = false;
    session.addListener(() {
      if (restarted || session.phase != Phase.plan) return;
      restarted = true;
      session.reset();
      session.run();
    });
    session.run();
    await tester.pump(tick);
    expect(restarted, isTrue);
    expect(session.phase, Phase.observe);
    await tester.pump(tick);
    expect(session.phase, Phase.plan);
    expect(session.calls, 0);
    session.takeOver();
    await tester.pump(tick);
    expect(session.history.map((trial) => trial.outcome), [
      Outcome.takeover,
      Outcome.takeover,
    ]);
  });

  test('discovery is scoped to position, schema and revision', () async {
    final b = DeliveryBoard(Scenario.detour);
    addTearDown(b.close);
    expect(b.steps, isEmpty);
    final key = b.target;
    expect(b.snapshot.available, {'east', 'north', 'south'});
    expect(b.dispatch(ExperimentAction(key, 'west')).error, Rejection.notReady);
    expect(
      b.dispatch(ExperimentAction(key, 'east', {'extra': 1})).error,
      Rejection.invalidArgs,
    );
    expect(
      b.dispatch(ExperimentAction(key, 'remote')).error,
      Rejection.unknownAction,
    );
    expect(
      b.dispatch(ExperimentAction(key, 'deliver')).error,
      Rejection.notReady,
    );
    expect(await b.execute(Tool.east, key), isTrue);
    expect(b.cell, 6);
    expect(b.snapshot.available, {'north', 'west', 'south'});
    expect(await b.execute(Tool.south, key), isFalse);
    expect(b.samples.single.observation!.values['mask'], 128);
    expect(
      b.trace.where((e) => e.kind == EventKind.action).single.source,
      EventSource.demo,
    );
    expect(destination(4, Tool.east, 0), isNull);
    expect(destination(5, Tool.west, 0), isNull);
  });

  test('scores use only observed obstacles and available tools', () async {
    final b = DeliveryBoard(Scenario.detour);
    addTearDown(b.close);
    const policy = TablePolicy();
    final initial = policy.scores(b.snapshot);
    expect(initial[Tool.east], greaterThan(initial[Tool.north]!));
    await b.execute(Tool.east, b.target);
    final next = policy.scores(b.snapshot);
    expect(next.containsKey(Tool.east), isFalse);
    expect(next[Tool.north], next[Tool.south]);
    expect(next[Tool.north], greaterThan(next[Tool.west]!));
  });

  for (final scenario in [Scenario.clear, Scenario.detour, Scenario.sealed]) {
    test(
      'same board, planned outcomes and independent oracle: ${scenario.name}',
      () async {
        for (final lane in [Lane.script, Lane.model]) {
          final s = AgentSession()..select(scenario: scenario, lane: lane);
          addTearDown(s.dispose);
          await singleSteps(s);
          final success =
              scenario == Scenario.clear ||
              (lane == Lane.model && scenario == Scenario.detour);
          expect(
            s.outcome,
            success
                ? Outcome.success
                : lane == Lane.script
                ? Outcome.blocked
                : Outcome.unreachable,
          );
          expect(s.board.delivered, success);
          expect(s.history.single.benchmark, isFalse);
          final path = s.board.samples
              .map((e) => e.observation!.values['cell'])
              .toList();
          if (scenario == Scenario.clear) {
            expect(path, [6, 7, 8, 9, 9]);
          } else if (success) {
            expect(path, [6, 1, 2, 3, 4, 9, 9]);
          } else {
            expect(path, [6]);
          }
          expect(
            s.attempts,
            success
                ? path.length
                : lane == Lane.script
                ? 2
                : 1,
          );
        }
      },
    );
  }

  test(
    'arrival alone does not deliver, exercise remains distinct from comparison',
    () async {
      final s = AgentSession()..select(scenario: Scenario.clear);
      addTearDown(s.dispose);
      for (var i = 0; i < 16; i++) {
        await s.step();
      }
      expect(s.board.cell, 9);
      expect(s.board.delivered, isFalse);
      expect(s.active, isTrue);
      await singleSteps(s);
      expect(s.history.single.outcome, Outcome.success);
      expect(Score(s.history, Scenario.clear, Lane.model).attempts, 0);
      expect(s.board.snapshot.available, isEmpty);
    },
  );

  test(
    'invalid outputs, exceptions and non-progressing tools stop safely',
    () async {
      for (final fn in <Decision>[
        (_) => 'private-example-token',
        (_) => throw StateError('secret'),
        (_) => 'west',
      ]) {
        final s = AgentSession(decision: fn);
        addTearDown(s.dispose);
        await singleSteps(s);
        expect(
          s.outcome,
          isIn([Outcome.invalid, Outcome.failed, Outcome.blocked]),
        );
        expect(s.board.cell, 5);
        expect(s.history.join(), isNot(contains('secret')));
        expect(s.log.join(), isNot(contains('private-example-token')));
        s.manual(Tool.east);
        expect(s.board.cell, 6);
        expect(s.history, hasLength(1));
      }
      final s = AgentSession(maxCalls: 2)..select(scenario: Scenario.clear);
      addTearDown(s.dispose);
      await singleSteps(s);
      expect(s.outcome, Outcome.budget);
      expect(s.calls, 2);
      expect(s.board.cell, 7);
    },
  );

  test(
    'semantic callback acknowledgement without a write never verifies',
    () async {
      final s = AgentSession(semanticInvoke: (_, __) {})
        ..select(lane: Lane.semantics);
      addTearDown(s.dispose);
      await singleSteps(s);
      expect(s.outcome, Outcome.failed);
      expect(s.board.delivered, isFalse);
    },
  );

  testWidgets(
    'absence of semantic target is separate from failure and takeover',
    (tester) async {
      final s = AgentSession(interval: const Duration(milliseconds: 5));
      addTearDown(s.dispose);
      s.run(compare: true);
      await tester.pump(const Duration(seconds: 1));
      expect(s.history.map((t) => t.outcome), [
        Outcome.blocked,
        Outcome.success,
        Outcome.unavailable,
      ]);
      expect(Score(s.history, s.scenario, Lane.semantics).attempts, 0);
      expect(Score(s.history, s.scenario, Lane.semantics).unsupported, 1);
      s.run(compare: true);
      await tester.pump(const Duration(milliseconds: 11));
      s.manual(Tool.east);
      final key = s.board.target;
      await tester.pump(const Duration(seconds: 3));
      expect(s.board.target, key);
      expect(s.history, hasLength(4));
      final score = Score(s.history, s.scenario, Lane.script);
      expect(score.attempts, 2);
      expect(score.failures, 1);
      expect(score.takeovers, 1);
      expect(score.passed, 0);
      s.select(scenario: Scenario.clear);
      expect(Score(s.history, s.scenario, Lane.model).attempts, 0);
    },
  );

  test(
    'a captured grant expires before return and on takeover without a manual move',
    () async {
      late void Function() saved;
      late AgentSession session;
      session = AgentSession(
        semanticInvoke: (_, grant) {
          saved = grant;
          session.takeOver();
          grant();
        },
      )..select(lane: Lane.semantics);
      addTearDown(session.dispose);
      await singleSteps(session);
      saved();
      expect(session.board.cell, start);
      expect(session.outcome, Outcome.takeover);
      expect(session.calls, 0);
      expect(session.history, hasLength(1));
    },
  );

  testWidgets('unmatched mounted semantic control is a counted failure', (
    tester,
  ) async {
    final session = AgentSession(
      semanticInvoke: (_, grant) {},
      interval: const Duration(milliseconds: 1),
    );
    addTearDown(session.dispose);
    session.run(compare: true);
    await tester.pump(const Duration(seconds: 1));
    final summary = Score(session.history, Scenario.detour, Lane.semantics);
    expect(summary.attempts, 1);
    expect(summary.failures, 1);
    expect(summary.unsupported, 0);
    expect(summary.rows.single.calls, 0);
  });

  test('each semantic grant may dispatch only once', () async {
    final session = AgentSession(
      semanticInvoke: (_, grant) {
        grant();
        grant();
      },
    )..select(lane: Lane.semantics);
    addTearDown(session.dispose);
    await singleSteps(session);
    expect(session.calls, 7);
    expect(session.board.revision, 7);
    expect(session.outcome, Outcome.success);
  });

  testWidgets('budget, reset and disposal suppress pending continuations', (
    tester,
  ) async {
    final s = AgentSession(
      interval: const Duration(milliseconds: 20),
      budget: const Duration(milliseconds: 50),
      semanticInvoke: (_, grant) => grant(),
    )..select(lane: Lane.semantics);
    s.run();
    await tester.pump(const Duration(milliseconds: 60));
    expect(s.outcome, Outcome.timeout);
    s.reset();
    final second = s.board;
    s.run();
    expect(second.closed, isTrue);
    await tester.pump(const Duration(milliseconds: 10));
    s.takeOver();
    s.manual(Tool.north);
    await tester.pump(const Duration(seconds: 2));
    expect(s.board.cell, 0);
    expect(s.history.last.outcome, Outcome.takeover);
    expect(s.history, hasLength(2));
    s.run(compare: true);
    s.dispose();
    await tester.pump(const Duration(seconds: 1));
    expect(s.board.closed, isTrue);
    expect(s.history, hasLength(2));
  });
}
