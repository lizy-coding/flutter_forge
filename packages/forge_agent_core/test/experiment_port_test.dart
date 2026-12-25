import 'package:flutter_test/flutter_test.dart';
import 'package:forge_agent_core/forge_agent_core.dart';

class _Probe extends ExperimentPort {
  factory _Probe() {
    late final _Probe port;
    return port = _Probe._((a) => port._commit(a), () async {
      port.releases++;
    });
  }
  _Probe._(
    void Function(ExperimentAction) commit,
    Future<void> Function() release,
  ) : super(
        ExperimentDescriptor('probe', {'tick': {}, 'noop': {}}),
        commit: commit,
        release: release,
      );
  @override
  int revision = 0;
  int? measured;
  bool reenter = false;
  Rejection? nested;
  int releases = 0;
  @override
  bool get canStart => !closed;
  @override
  List<DemoStep> get steps => const [
    (name: 'tick', args: {}),
    (name: 'tick', args: {}),
  ];
  @override
  ExperimentSnapshot get snapshot => ExperimentSnapshot(
    experimentId: descriptor.id,
    target: target,
    closed: closed,
    available: descriptor.actions.keys,
    parameters: {'count': revision},
    observation: measured != revision
        ? null
        : Observation(target, 'probe', {'count': revision}),
  );

  ActionReceipt send([String name = 'tick']) =>
      dispatch(ExperimentAction(target, name));
  @override
  Rejection? validate(ExperimentAction action) => null;
  void _commit(ExperimentAction action) {
    if (reenter) nested = send().error;
    if (action.name == 'tick') revision++;
  }

  void observe() {
    measured = revision;
    syncObservation();
  }

  @override
  String actionSummary(ExperimentAction action) => action.name;
  @override
  String observationSummary(Observation result) => 'count';
}

void main() {
  late _Probe port;
  setUp(() => port = _Probe());
  tearDown(() => port.close());

  test(
    'P2 review is bounded and snapshots remain immutable while replaying',
    () {
      for (var i = 0; i < 45; i++) {
        port.send();
        port.observe();
        port.observe();
      }
      expect(port.samples, hasLength(40));
      expect(port.samples.first.target.revision, 6);
      expect(port.samples.last.target.revision, 45);
      expect(() => port.samples.clear(), throwsUnsupportedError);
      expect(
        () => port.samples.last.observation!.values['count'] = 9,
        throwsUnsupportedError,
      );
      final key = port.target;
      port.clearHistory();
      expect(port.samples, isEmpty);
      expect(port.target, key);
    },
  );

  test(
    'C02 takeover preserves independent waiters and correlates observations',
    () async {
      final demo = port.startDemo();
      final external = port.waitForObservation(port.target);
      final manual = port.send();
      port.observe();
      await demo;
      expect(await external, ObservationResult.superseded);
      expect(port.trace.last.actionId, manual.actionId);
      expect(port.trace.last.runId, isNull);
    },
  );

  test('C01 rejects invalid writes and recursive commits', () {
    final key = port.target;
    expect(port.send('raw').error, Rejection.unknownAction);
    expect(
      port.dispatch(ExperimentAction(key, 'tick', {'payload': 'secret'})).error,
      Rejection.invalidArgs,
    );
    expect(port.target, key);
    expect(port.trace, isEmpty);
    port.reenter = true;
    expect(port.send().status, ActionStatus.applied);
    expect(port.nested, Rejection.busy);
    expect(
      port.dispatch(ExperimentAction(key, 'tick')).error,
      Rejection.staleRevision,
    );
    expect(port.revision, 1);
  });

  test(
    'C02 synchronous, late and repeated signals settle exactly once',
    () async {
      port.observe();
      expect(
        await port.waitForObservation(port.target),
        ObservationResult.observed,
      );
      final pending = port.waitForObservation(port.send().target);
      port.send();
      port.observe();
      port.observe();
      expect(await pending, ObservationResult.superseded);
      final delayed = port.waitForObservation(port.send().target);
      port.observe();
      port.observe();
      expect(await delayed, ObservationResult.observed);
    },
  );

  testWidgets('C02 timeout cannot revive a demo on late measurement', (
    tester,
  ) async {
    final demo = port.startDemo();
    await tester.pump(const Duration(seconds: 3));
    await demo;
    expect(port.state, DemoState.timedOut);
    port.observe();
    await tester.pump(const Duration(seconds: 4));
    expect(port.revision, 1);
    expect(port.results, isEmpty);
  });

  testWidgets('C03 duplicate start, unchanged takeover and cancelled timer', (
    tester,
  ) async {
    final run = port.startDemo();
    await port.startDemo();
    expect(port.revision, 1);
    port.observe();
    await tester.pump();
    expect(port.results.length, 1);
    expect(port.send('noop').status, ActionStatus.unchanged);
    await tester.pump(const Duration(seconds: 3));
    await run;
    expect(port.state, DemoState.stopped);
    expect(port.revision, 1);
    final restarted = port.startDemo();
    port.stopDemo();
    await restarted;
    expect(port.revision, 2);
  });

  test('C04 separate identities, pending close, idempotent disposal', () async {
    final other = _Probe();
    addTearDown(other.close);
    expect(
      other.dispatch(ExperimentAction(port.target, 'tick')).error,
      Rejection.wrongSession,
    );
    final waiting = port.waitForObservation(port.target);
    await Future.wait([port.close(), port.close()]);
    expect(await waiting, ObservationResult.closed);
    expect(port.releases, 1);
    expect(port.send().error, Rejection.closed);
    expect(other.send().status, ActionStatus.applied);
    expect(other.trace.single.seq, 1);
  });

  test('C05 bounded summaries and immutable historical scalar data', () {
    final first = port.snapshot;
    for (var i = 0; i < 100; i++) {
      port.send();
    }
    expect(port.trace.map((e) => e.seq), List.generate(40, (i) => i + 61));
    expect(first.parameters['count'], 0);
    expect(() => first.parameters['count'] = 9, throwsUnsupportedError);
    expect(
      () => Observation(port.target, 'nested', {'mutable': []}),
      throwsArgumentError,
    );
    port.dispatch(
      ExperimentAction(port.target, 'secret', {'token': 'untrusted'}),
    );
    expect(port.trace.join(), isNot(contains('untrusted')));
  });
}
