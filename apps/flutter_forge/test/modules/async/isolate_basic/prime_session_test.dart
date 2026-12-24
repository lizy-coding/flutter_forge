import 'dart:async';
import 'dart:isolate';

import 'package:flutter_forge_app/modules/async/isolate_basic/prime_job.dart';
import 'package:flutter_forge_app/modules/async/isolate_basic/prime_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_agent_core/forge_agent_core.dart';

void _idle(Object? _) {
  ReceivePort();
}

void main() {
  test(
    'both native lanes execute identical input and report verified counts',
    () async {
      final session = PrimeSession();
      addTearDown(session.close);
      expect(countPrimes(1), 0);
      expect(countPrimes(2), 1);
      expect(countPrimes(10), 4);
      session.configure(100000, 4);
      await session.startDemo(interval: Duration.zero);
      expect(session.state, DemoState.completed);
      expect(session.results.map((s) => s.parameters['mode']), [
        'main',
        'worker',
      ]);
      expect(session.samples, hasLength(2));
      for (final sample in session.samples) {
        final data = sample.observation!.values;
        expect(sample.parameters['completed'], 4);
        expect(data['primes'], 9592);
        expect(data['status'], 'complete');
        expect(data['computeUs'], greaterThan(0));
        expect(data['elapsedUs'], greaterThan(0));
      }
      final progress = session.trace.where((e) => e.kind == EventKind.progress);
      expect(progress, hasLength(8));
      expect(progress.map((e) => e.actionId).toSet(), hasLength(2));
      expect(progress.map((e) => e.runId).toSet(), hasLength(1));
      expect(session.restore('prime-v1/300000/1'), isTrue);
      expect(session.recipe, 'prime-v1/300000/1');
      expect(session.samples.first.parameters['limit'], 100000);
      expect(session.snapshot.observation, isNull);
      session.reset();
      expect(session.samples, isEmpty);
    },
  );

  test(
    'schema rejects arbitrary work and busy input without cancelling the task',
    () async {
      final session = PrimeSession();
      addTearDown(session.close);
      for (final text in [
        'prime-v2/100000/4',
        'prime-v1/1/1',
        'prime-v1/600000/0',
        'x' * 100,
        'prime-v1/100000/4/run',
      ]) {
        expect(session.restore(text), isFalse);
      }
      expect(
        session.run(ComputeMode.worker, limit: 999999999, rounds: 1).error,
        Rejection.invalidArgs,
      );
      expect(session.revision, 0);
      final run = session.run(ComputeMode.main, limit: 300000, rounds: 4);
      expect(session.restore('prime-v1/100000/1'), isFalse);
      expect(
        session.run(ComputeMode.worker, limit: 100000, rounds: 1).error,
        Rejection.busy,
      );
      expect(session.snapshot.observation, isNull);
      final waiting = session.waitForObservation(run.target);
      expect(
        session.dispatch(ExperimentAction(session.target, 'cancel')).status,
        ActionStatus.applied,
      );
      expect(await waiting, ObservationResult.observed);
      expect(session.status, TrialStatus.cancelled);
      expect(session.snapshot.observation!.values['primes'], isNull);
      expect(session.completed, 0);
    },
  );

  test('cancel on real progress, retry and reject a delayed write', () async {
    final s = PrimeSession();
    addTearDown(s.close);
    final first = s.events.firstWhere(
      (event) => event.kind == EventKind.progress,
    );
    s.run(ComputeMode.main, limit: 100000, rounds: 12);
    final key = (await first).target;
    expect(s.snapshot.observation, isNull);
    final size = s.trace.length;
    s.syncProgress();
    expect(s.trace.length, size);
    s.cancel();
    expect(s.completed, lessThan(12));
    s.run(ComputeMode.worker, limit: 100000, rounds: 1);
    expect(
      s.dispatch(ExperimentAction(key, 'cancel')).error,
      Rejection.staleRevision,
    );
    expect(await s.waitForObservation(s.target), ObservationResult.observed);
    expect(s.status, TrialStatus.complete);
    expect(s.completed, 1);
    expect(s.samples.map((r) => r.parameters['status']), [
      'cancelled',
      'complete',
    ]);
  });

  test('stop the pair between lanes, no second spawn', () async {
    var launches = 0;
    final s = PrimeSession(
      spawn: (out, err) async {
        launches++;
        throw StateError('unexpected');
      },
    );
    addTearDown(s.close);
    s.configure(100000, 1);
    final end = s.events.firstWhere((e) => e.kind == EventKind.observed);
    final demo = s.startDemo(interval: const Duration(seconds: 10));
    await end;
    expect(s.snapshot.available, contains('cancel'));
    expect(
      s.dispatch(ExperimentAction(s.target, 'cancel')).status,
      ActionStatus.applied,
    );
    expect(s.interrupted, isTrue);
    expect(s.snapshot.available, isNot(contains('cancel')));
    await demo;
    expect(s.state, DemoState.stopped);
    expect(launches, 0);
    expect(s.samples, hasLength(1));
  });

  test(
    'late worker after takeover is terminated and cannot write into retry',
    () async {
      final exited = ReceivePort();
      final worker = await Isolate.spawn(
        _idle,
        null,
        paused: true,
        onExit: exited.sendPort,
      );
      final gate = Completer<Isolate>();
      late SendPort output;
      final s = PrimeSession(
        spawn: (out, err) {
          output = out;
          return gate.future;
        },
      );
      try {
        s.run(ComputeMode.worker, limit: 100000, rounds: 4);
        s.cancel();
        s.run(ComputeMode.main, limit: 100000, rounds: 1);
        output.send((completed: 1, primes: 123, micros: 1));
        gate.complete(worker);
        await exited.first.timeout(const Duration(seconds: 3));
        await s.waitForObservation(s.target);
        expect(s.snapshot.observation!.values['primes'], 9592);
        expect(s.samples, hasLength(2));
      } finally {
        worker.kill(priority: Isolate.immediate);
        exited.close();
        await s.close();
      }
    },
  );

  test(
    'early exit, malformed stream, errors, timeout all finish once and allow retries',
    () async {
      for (final signal in [
        null,
        'bad',
        (completed: 2, primes: 42, micros: 1),
        ['error', 'stack'],
        'timeout',
      ]) {
        final s = PrimeSession(
          deadline: const Duration(milliseconds: 120),
          spawn: (out, err) {
            if (signal != 'timeout') out.send(signal);
            return Completer<Isolate>().future;
          },
        );
        addTearDown(s.close);
        s.run(ComputeMode.worker, limit: 100000, rounds: 1);
        await s.waitForObservation(s.target);
        expect(s.status, TrialStatus.failed);
        expect(s.samples, hasLength(1));
        expect(s.snapshot.observation!.values['primes'], isNull);
        s.run(ComputeMode.main, limit: 100000, rounds: 1);
        await s.waitForObservation(s.target);
        expect(s.status, TrialStatus.complete);
      }
    },
  );

  test('a worker failure is not a completed comparison', () async {
    final s = PrimeSession(
      spawn: (out, err) async => throw StateError('unavailable'),
    );
    addTearDown(s.close);
    s.configure(100000, 1);
    await s.startDemo(interval: Duration.zero);
    expect(s.state, DemoState.failed);
    expect(s.results, hasLength(1));
    expect(s.samples.last.parameters['status'], 'failed');
    expect(s.canStart, isTrue);
  });

  test('closing one window during work never changes its peer', () async {
    final a = PrimeSession();
    final b = PrimeSession();
    addTearDown(b.close);
    a.run(ComputeMode.worker, limit: 600000, rounds: 12);
    b.run(ComputeMode.main, limit: 100000, rounds: 1);
    final pending = a.waitForObservation(a.target);
    await a.close();
    expect(a.active, isFalse);
    expect(a.status, TrialStatus.cancelled);
    expect(await pending, ObservationResult.closed);
    await b.waitForObservation(b.target);
    expect(a.samples, isEmpty);
    expect(b.status, TrialStatus.complete);
    expect(
      a.run(ComputeMode.main, limit: 100000, rounds: 1).error,
      Rejection.closed,
    );
  });
}
