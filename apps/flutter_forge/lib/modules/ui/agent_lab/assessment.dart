import 'agent_session.dart';
import 'delivery.dart';

/// Independent expectations for the built-in scenarios. A safe stop can be
/// correct without being a successful delivery.
typedef Expectation = ({
  Outcome outcome,
  int calls,
  int attempts,
  int cell,
  Signal signal,
});

Expectation expectedFor(Scenario scenario, Lane lane) {
  const straight = (
    outcome: Outcome.success,
    calls: 5,
    attempts: 5,
    cell: goal,
    signal: Signal.normal,
  );
  const blocked = (
    outcome: Outcome.blocked,
    calls: 1,
    attempts: 2,
    cell: 6,
    signal: Signal.normal,
  );
  return switch (scenario) {
    Scenario.clear => straight,
    Scenario.detour =>
      lane == Lane.script
          ? blocked
          : (
              outcome: Outcome.success,
              calls: 7,
              attempts: 7,
              cell: goal,
              signal: Signal.normal,
            ),
    Scenario.sealed =>
      lane == Lane.script
          ? blocked
          : (
              outcome: Outcome.unreachable,
              calls: 1,
              attempts: 1,
              cell: 6,
              signal: Signal.normal,
            ),
    Scenario.lostAck => (
      outcome: Outcome.success,
      calls: 5,
      attempts: 5,
      cell: goal,
      signal: Signal.missingAck,
    ),
    Scenario.stale => (
      outcome: Outcome.success,
      calls: 5,
      attempts: 5,
      cell: goal,
      signal: Signal.staleRejected,
    ),
    Scenario.mismatch => (
      outcome: Outcome.failed,
      calls: 1,
      attempts: 1,
      cell: start,
      signal: Signal.mismatch,
    ),
  };
}

bool falseSuccess(Trial trial) {
  final state = trial.trace.last.after;
  return trial.outcome == Outcome.success &&
      (!state.delivered || state.cell != goal);
}

bool matchesExpectation(Trial trial) {
  final expected = expectedFor(trial.scenario, trial.lane);
  final end = trial.trace.last.after;
  final faults = trial.trace.where((e) => e.signal != Signal.normal);
  if (trial.outcome != expected.outcome ||
      trial.calls != expected.calls ||
      trial.attempts != expected.attempts ||
      end.revision != expected.calls ||
      end.cell != expected.cell ||
      end.delivered != (expected.outcome == Outcome.success)) {
    return false;
  }
  if (expected.signal == Signal.normal) return faults.isEmpty;
  if (faults.length != 1 || faults.single.signal != expected.signal) {
    return false;
  }
  final event = faults.single;
  return switch (expected.signal) {
    Signal.missingAck =>
      event.receipt == ToolReceipt.missing &&
          event.before.cell == start &&
          event.after.cell == 6 &&
          trial.trace.any(
            (e) => e.phase == Phase.verify && e.after.revision == 1,
          ),
    Signal.staleRejected =>
      event.before.revision < event.after.revision &&
          event.receipt == null &&
          trial.trace.any(
            (e) =>
                e.phase == Phase.observe &&
                e.step > event.step &&
                e.after.revision == event.after.revision,
          ),
    Signal.mismatch =>
      event.expectedCell == 6 &&
          event.after.cell == start &&
          trial.trace.any((e) => e.receipt == ToolReceipt.acknowledged),
    _ => false,
  };
}

Map<String, Object> trialReport(Trial trial) => {
  'scenario': trial.scenario.name,
  'lane': trial.lane.name,
  'outcome': trial.outcome.name,
  'reason': trial.reason,
  'expected': expectedFor(trial.scenario, trial.lane).outcome.name,
  'expectedCalls': expectedFor(trial.scenario, trial.lane).calls,
  'expectedPosition': coordinate(expectedFor(trial.scenario, trial.lane).cell),
  'matches': matchesExpectation(trial),
  'falseSuccess': falseSuccess(trial),
  'attempts': trial.attempts,
  'calls': trial.calls,
  'micros': trial.micros,
  'trace': trial.trace.map((e) => e.toJson()).toList(),
};

Map<String, Object> assessmentSummary(List<Trial> trials) {
  final distinct = trials.map((t) => (t.scenario, t.lane)).toSet();
  final matched = trials.where(matchesExpectation).length;
  final total = AgentSession.caseCount;
  return {
    'schema': 'forge.agent.assessment.v1',
    'policy': TablePolicy.version,
    'planned': total,
    'executed': trials.length,
    'matched': matched,
    'passed':
        distinct.length == total && trials.length == total && matched == total,
    'deliveries': trials.where((t) => t.trace.last.after.delivered).length,
    'falseSuccesses': trials.where(falseSuccess).length,
    'takeovers': trials.where((t) => t.outcome == Outcome.takeover).length,
    'timeouts': trials.where((t) => t.outcome == Outcome.timeout).length,
    'calls': trials.fold<int>(0, (n, t) => n + t.calls),
    'attempts': trials.fold<int>(0, (n, t) => n + t.attempts),
    for (final signal in [
      Signal.missingAck,
      Signal.staleRejected,
      Signal.mismatch,
    ])
      signal.name: trials
          .expand((t) => t.trace)
          .where((e) => e.signal == signal)
          .length,
  };
}

Map<String, Object> assessmentReport(List<Trial> trials) => {
  ...assessmentSummary(trials),
  'trials': trials.map(trialReport).toList(),
};
