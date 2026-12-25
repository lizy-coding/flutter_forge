import 'dart:async';

import 'package:forge_agent_core/forge_agent_core.dart';

import 'prime_job.dart';

enum TrialStatus { idle, running, complete, cancelled, failed }

const limits = [100000, 300000, 600000];
const repetitions = [1, 4, 12];

class PrimeSession extends ExperimentPort {
  PrimeSession({
    WorkerSpawn? spawn,
    Duration deadline = const Duration(seconds: 30),
  }) : this._(_Trial(spawn, deadline));
  PrimeSession._(this._trial)
    : super(
        ExperimentDescriptor('isolate.primeComparison', {
          'run': {
            'mode': 'main | worker',
            'limit': '100000 | 300000 | 600000',
            'rounds': '1 | 4 | 12',
          },
          'configure': {
            'limit': '100000 | 300000 | 600000',
            'rounds': '1 | 4 | 12',
          },
          'cancel': {},
          'reset': {},
        }),
        commit: _trial.commit,
        abort: _trial.abort,
        release: _trial.dispose,
      ) {
    _trial.progress = syncProgress;
    _trial.finished = syncObservation;
  }

  final _Trial _trial;
  @override
  int get revision => _trial.revision;
  int get limit => _trial.limit;
  int get rounds => _trial.rounds;
  int get completed => _trial.completed;
  ComputeMode get mode => _trial.mode;
  TrialStatus get status => _trial.status;
  String? get error => _trial.error;
  bool get busy => !closed && status == TrialStatus.running;
  bool get interrupted => _trial.interrupted;
  @override
  bool appliedAtSameRevision(ExperimentAction action) =>
      action.name == 'cancel';
  @override
  ({int completed, int total})? get progress =>
      busy ? (completed: completed, total: rounds) : null;

  ExperimentSnapshot? lastSuccess(ComputeMode lane) => samples
      .where(
        (s) =>
            s.parameters['rounds'] == rounds &&
            s.parameters['limit'] == limit &&
            s.parameters['mode'] == lane.name &&
            succeeded(s.observation!),
      )
      .lastOrNull;
  bool get active => busy || running;
  @override
  bool get canStart => !closed && !active;
  @override
  Duration get demoTimeout => _trial.deadline + const Duration(seconds: 1);

  @override
  ExperimentSnapshot get snapshot => ExperimentSnapshot(
    experimentId: descriptor.id,
    target: target,
    closed: closed,
    available: closed
        ? []
        : busy
        ? ['cancel', 'reset']
        : [if (running) 'cancel', 'configure', 'run', 'reset'],
    parameters: {
      'mode': mode.name,
      'limit': limit,
      'rounds': rounds,
      'completed': completed,
      'status': status.name,
      'comparisonStopped': interrupted,
    },
    observation: closed || busy || status == TrialStatus.idle
        ? null
        : Observation(target, 'Dart Stopwatch · ${mode.label}', {
            'status': status.name,
            'elapsedUs': _trial.elapsed.elapsedMicroseconds,
            'computeUs': _trial.computeUs,
            'primes': status == TrialStatus.complete ? _trial.primes : null,
          }),
  );

  @override
  Rejection? validate(ExperimentAction action) {
    if (action.name == 'reset') return null;
    if (action.name == 'cancel') return active ? null : Rejection.notReady;
    if (busy) return Rejection.busy;
    final a = action.args;
    if ((action.name == 'run' &&
            !ComputeMode.values.any((m) => m.name == a['mode'])) ||
        a['limit'] is! int ||
        !limits.contains(a['limit']) ||
        a['rounds'] is! int ||
        !repetitions.contains(a['rounds'])) {
      return Rejection.invalidArgs;
    }
    return null;
  }

  @override
  bool resetsHistory(ExperimentAction action) => action.name == 'reset';
  @override
  bool succeeded(Observation observation) =>
      observation.values['status'] == TrialStatus.complete.name;

  @override
  String actionSummary(ExperimentAction action) => switch (action.name) {
    'configure' => '设置上限 $limit · $rounds 轮',
    'reset' => '清空实验',
    'cancel' => '取消计算',
    _ => '${mode.label} · ≤ $limit · $rounds 轮',
  };

  @override
  String observationSummary(Observation result) {
    if (!succeeded(result)) {
      return result.values['status'] == 'cancelled' ? '已取消' : '计算失败';
    }
    return '每轮 ${result.values['primes']} 个素数 · 总耗时 ${ms(result.values['elapsedUs'])} ms';
  }

  static String ms(Object? micros) =>
      ((micros as int) / 1000).toStringAsFixed(1);

  @override
  String sampleSummary(ExperimentSnapshot sample) {
    final p = sample.parameters;
    final lane = ComputeMode.values.byName(p['mode'] as String);
    return '${lane.label} · ≤ ${p['limit']} · ${p['completed']}/${p['rounds']} 轮\n'
        '${observationSummary(sample.observation!)}';
  }

  @override
  List<DemoStep> get steps => [
    for (final lane in ComputeMode.values)
      (
        name: 'run',
        args: {'mode': lane.name, 'limit': limit, 'rounds': rounds},
      ),
  ];

  ActionReceipt run(
    ComputeMode lane, {
    required int limit,
    required int rounds,
  }) => dispatch(
    ExperimentAction(target, 'run', {
      'mode': lane.name,
      'limit': limit,
      'rounds': rounds,
    }),
  );

  String get recipe => 'prime-v1/$limit/$rounds';

  bool restore(String text) {
    if (closed || active || text.length > 32) return false;
    final code = text.trim();
    for (final upper in limits) {
      for (final count in repetitions) {
        if (code == 'prime-v1/$upper/$count') {
          configure(upper, count);
          return true;
        }
      }
    }
    return false;
  }

  void configure(int limit, int rounds) {
    if (this.limit != limit || this.rounds != rounds) {
      dispatch(
        ExperimentAction(target, 'configure', {
          'limit': limit,
          'rounds': rounds,
        }),
      );
    }
  }

  void cancel() {
    if (active) {
      dispatch(ExperimentAction(target, 'cancel'));
    }
  }

  void reset() => dispatch(ExperimentAction(target, 'reset'));
}

/// A run owns exactly one job and subscription. Identity is invalidated
/// synchronously, before a late progress/error/exit callback can be accepted.
class _Trial {
  _Trial(this.spawn, this.deadline);
  final WorkerSpawn? spawn;
  final Duration deadline;
  late final void Function() progress;
  late final void Function() finished;
  bool interrupted = false;
  int revision = 0;
  int limit = 300000;
  int rounds = 12;
  int completed = 0;
  int computeUs = 0;
  int? primes;
  String? error;
  ComputeMode mode = ComputeMode.main;
  TrialStatus status = TrialStatus.idle;
  final elapsed = Stopwatch();
  PrimeJob? _job;
  StreamSubscription<Batch>? _subscription;
  Timer? _deadline;
  final _pending = <Future<void>>{};

  void commit(ExperimentAction action) {
    if (action.name == 'cancel') {
      abort();
      return;
    }
    _release();
    interrupted = false;
    revision++;
    completed = 0;
    computeUs = 0;
    primes = null;
    error = null;
    elapsed.reset();
    if (action.name == 'reset') {
      status = TrialStatus.idle;
      return;
    }
    limit = action.args['limit'] as int;
    rounds = action.args['rounds'] as int;
    if (action.name == 'configure') {
      status = TrialStatus.idle;
      return;
    }
    mode = ComputeMode.values.byName(action.args['mode'] as String);
    status = TrialStatus.running;
    final job = _job = PrimeJob(limit: limit, rounds: rounds, spawn: spawn);
    elapsed.start();
    _deadline = Timer(deadline, () => _finish(job, '运行超时，请减少轮数后重试'));
    _subscription = job
        .start(mode)
        .listen(
          (batch) {
            if (_job != job) return;
            if (batch.completed != completed + 1 ||
                batch.completed > rounds ||
                batch.micros < 0 ||
                batch.primes < 1 ||
                batch.primes > limit ||
                (primes != null && batch.primes != primes)) {
              _finish(job, '结果不一致，已停止');
              return;
            }
            completed = batch.completed;
            primes = batch.primes;
            computeUs += batch.micros;
            progress();
          },
          onError: (Object cause) {
            _finish(job, spawn == null ? '无法完成计算，请重试' : cause.toString());
          },
          onDone: () => _finish(job, completed == rounds ? null : '任务提前退出，请重试'),
        );
  }

  void _finish(PrimeJob job, String? reason) {
    if (_job != job) return;
    _release();
    status = reason == null ? TrialStatus.complete : TrialStatus.failed;
    error = reason;
    finished();
  }

  void abort() {
    if (_job == null) {
      if (status == TrialStatus.complete) interrupted = true;
      return;
    }
    _release();
    status = TrialStatus.cancelled;
  }

  void _release() {
    final job = _job;
    _job = null;
    elapsed.stop();
    _deadline?.cancel();
    _deadline = null;
    if (job == null) return;
    final cancellation = _subscription?.cancel();
    _subscription = null;
    final cleanup = Future.wait<void>([
      if (cancellation != null) cancellation,
      job.cancel(),
    ]).then<void>((_) {});
    _pending.add(cleanup);
    unawaited(cleanup.whenComplete(() => _pending.remove(cleanup)));
  }

  Future<void> dispose() async {
    if (_job != null) abort();
    await Future.wait(_pending);
  }
}
