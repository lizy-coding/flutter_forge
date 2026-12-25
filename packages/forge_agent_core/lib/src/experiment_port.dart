part of '../forge_agent_core.dart';

/// One instance per experiment. All commits are synchronous on this isolate.
/// Awaiting a rendered frame never holds the write guard.
abstract class ExperimentPort {
  ExperimentPort(
    this.descriptor, {
    required void Function(ExperimentAction) commit,
    Future<void> Function()? release,
    void Function()? abort,
  }) : _abort = abort,
       _commit = commit,
       _release = release;
  final void Function(ExperimentAction) _commit;
  final Future<void> Function()? _release;
  final void Function()? _abort;
  final _samples = <ExperimentSnapshot>[];
  List<ExperimentSnapshot> get samples => List.unmodifiable(_samples);

  /// Read-only history. Modules choose which scalars are safe to display.
  String sampleSummary(ExperimentSnapshot sample) =>
      observationSummary(sample.observation!);

  /// Terminal failures are observable, but cannot advance an automatic plan.
  bool succeeded(Observation observation) => true;
  Duration get demoTimeout => const Duration(seconds: 2);

  /// In-place terminal transitions preserve the version awaited by clients.
  bool appliedAtSameRevision(ExperimentAction action) => false;

  ({int completed, int total})? get progress => null;
  ({RevisionKey key, int completed})? _reported;

  /// Read only the adapter's current counters. Listeners cannot inject text
  /// or forge progress for an older action.
  void syncProgress() {
    if (closed || _lastObserved == target) return;
    final value = progress;
    final origin = _origin;
    if (value == null ||
        origin == null ||
        origin.key != target ||
        value.completed < 1 ||
        value.completed > value.total) {
      return;
    }
    if (_reported?.key == target && _reported!.completed >= value.completed) {
      return;
    }
    _reported = (key: target, completed: value.completed);
    _record(
      EventKind.progress,
      EventSource.system,
      '进度 ${value.completed}/${value.total}',
      actionId: origin.actionId,
      runId: origin.run,
    );
  }

  final ExperimentDescriptor descriptor;
  final Object _sessionId = Object();
  int get revision;
  RevisionKey get target => (sessionId: _sessionId, revision: revision);
  ExperimentSnapshot get snapshot;
  Rejection? validate(ExperimentAction action);
  String actionSummary(ExperimentAction action);
  String observationSummary(Observation result);
  List<DemoStep> get steps;
  bool get canStart;
  bool resetsHistory(ExperimentAction action) => false;

  final _events = StreamController<ExperimentEvent>.broadcast();
  Stream<ExperimentEvent> get events => _events.stream;
  final _trace = <ExperimentEvent>[];
  List<ExperimentEvent> get trace => List.unmodifiable(_trace);
  final _results = <ExperimentSnapshot>[];
  List<ExperimentSnapshot> get results => List.unmodifiable(_results);

  int _seq = 0;
  int _generation = 0;
  int? _run;
  bool _writing = false;
  bool _closed = false;
  bool get closed => _closed;
  DemoState _state = DemoState.idle;
  DemoState get state => _state;
  bool get running => _run != null;
  int _step = 0;
  int get step => _step;
  RevisionKey? _lastObserved;
  ({RevisionKey key, Object actionId, int? run})? _origin;
  Timer? _pause;
  Completer<void>? _resume;
  final _waiting =
      <Completer<ObservationResult>, ({RevisionKey key, int? run})>{};

  void _record(
    EventKind kind,
    EventSource source,
    String summary, {
    Object? actionId,
    int? runId,
  }) {
    if (closed) return;
    final event = (
      seq: ++_seq,
      source: source,
      kind: kind,
      target: target,
      actionId: actionId,
      runId: runId,
      summary: summary,
    );
    if (_trace.length == 40) _trace.removeAt(0);
    _trace.add(event);
    _events.add(event);
  }

  ActionReceipt dispatch(ExperimentAction action) => _dispatch(action, null);

  ActionReceipt _dispatch(ExperimentAction action, int? run) {
    ActionReceipt reply(ActionStatus status, [Rejection? error]) => (
      actionId: action.actionId,
      target: target,
      status: status,
      error: error,
    );
    ActionReceipt reject(Rejection error) =>
        reply(ActionStatus.rejected, error);
    if (closed) return reject(Rejection.closed);
    if (_writing) return reject(Rejection.busy);
    if (action.target.sessionId != _sessionId) {
      return reject(Rejection.wrongSession);
    }
    if (run != null && run != _run) return reject(Rejection.cancelled);
    if (action.target != target) return reject(Rejection.staleRevision);
    final schema = descriptor.actions[action.name];
    if (schema == null) return reject(Rejection.unknownAction);
    if (schema.length != action.args.length ||
        !schema.keys.every(action.args.containsKey)) {
      return reject(Rejection.invalidArgs);
    }
    _writing = true;
    try {
      final failure = validate(action);
      if (failure != null) return reject(failure);
      if (run == null) stopDemo();
      if (closed) return reject(Rejection.closed);
      if (run != null && run != _run) return reject(Rejection.cancelled);
      _commit(action);
      if (resetsHistory(action)) clearHistory();
      if (target != action.target) {
        _origin = (key: target, actionId: action.actionId, run: run);
      }
      _record(
        EventKind.action,
        run == null ? EventSource.user : EventSource.demo,
        actionSummary(action),
        actionId: action.actionId,
        runId: run,
      );
      syncObservation();
      return reply(
        target != action.target || appliedAtSameRevision(action)
            ? ActionStatus.applied
            : ActionStatus.unchanged,
      );
    } finally {
      _writing = false;
    }
  }

  /// Adapters call this on external invalidation or a matching post-frame read.
  /// A synchronous observation is also checked at the end of every dispatch.
  void syncObservation() {
    if (closed) return;
    final current = snapshot;
    final result = current.observation;
    if (result != null && result.target == target && _lastObserved != target) {
      _lastObserved = target;
      if (_samples.length == 40) _samples.removeAt(0);
      _samples.add(current);
      final origin = _origin?.key == target ? _origin : null;
      _record(
        EventKind.observed,
        EventSource.system,
        observationSummary(result),
        actionId: origin?.actionId,
        runId: origin?.run,
      );
    }
    for (final entry in _waiting.entries.toList()) {
      if (entry.key.isCompleted) continue;
      if (entry.value.key != target) {
        entry.key.complete(ObservationResult.superseded);
      } else if (result?.target == target) {
        entry.key.complete(ObservationResult.observed);
      }
    }
  }

  /// Registration and the initial snapshot check cannot interleave with
  /// another event on this isolate. Cleanup runs before the caller resumes.
  Future<ObservationResult> waitForObservation(
    RevisionKey key, {
    Duration timeout = const Duration(seconds: 2),
  }) => _wait(key, timeout, null);

  Future<ObservationResult> _wait(RevisionKey key, Duration timeout, int? run) {
    if (closed) return Future.value(ObservationResult.closed);
    if (key != target) return Future.value(ObservationResult.superseded);
    if (snapshot.observation?.target == key) {
      return Future.value(ObservationResult.observed);
    }
    final pending = Completer<ObservationResult>();
    _waiting[pending] = (key: key, run: run);
    final timer = Timer(timeout, () {
      if (!pending.isCompleted) pending.complete(ObservationResult.timedOut);
    });
    return pending.future.whenComplete(() {
      timer.cancel();
      _waiting.remove(pending);
    });
  }

  void _interrupt(ObservationResult result) {
    final interrupted = _run;
    _run = null;
    _pause?.cancel();
    _pause = null;
    _resume?.complete();
    _resume = null;
    for (final entry in _waiting.entries) {
      if (result == ObservationResult.closed ||
          entry.value.run == interrupted) {
        if (!entry.key.isCompleted) entry.key.complete(result);
      }
    }
  }

  void stopDemo() {
    if (!running) return;
    final run = _run;
    _interrupt(ObservationResult.cancelled);
    _state = DemoState.stopped;
    _abort?.call();
    syncObservation();
    _record(EventKind.stopped, EventSource.user, '已接管，保留当前状态', runId: run);
  }

  /// Resetting the domain does not rewind sequence numbers or run tokens.
  void clearHistory() {
    _trace.clear();
    _samples.clear();
    _results.clear();
    if (!running) {
      _state = DemoState.idle;
      _step = 0;
    }
  }

  Future<void> startDemo({
    Duration interval = const Duration(milliseconds: 800),
    Duration? timeout,
  }) async {
    if (closed || running || _writing || !canStart) return;
    final plan = steps;
    final run = _run = ++_generation;
    _state = DemoState.running;
    _results.clear();
    _step = 0;
    _record(EventKind.started, EventSource.user, '启动本地演示', runId: run);
    try {
      for (final item in plan) {
        if (run != _run) return;
        _step++;
        final receipt = _dispatch(
          ExperimentAction(target, item.name, item.args),
          run,
        );
        if (receipt.error != null || run != _run) return;
        final result = await _wait(receipt.target, timeout ?? demoTimeout, run);
        if (run != _run) return;
        if (result == ObservationResult.timedOut) {
          _state = DemoState.timedOut;
          _abort?.call();
          syncObservation();
          _record(
            EventKind.timedOut,
            EventSource.system,
            '观测超时，演示已停止',
            runId: run,
          );
          return;
        }
        if (result != ObservationResult.observed || receipt.target != target) {
          return;
        }
        final current = snapshot;
        final observed = current.observation;
        if (observed == null || !succeeded(observed)) return;
        _results.add(current);
        if (_step < plan.length) {
          final resume = _resume = Completer<void>();
          _pause = Timer(interval, () {
            _resume = null;
            _pause = null;
            resume.complete();
          });
          await resume.future;
          if (run != _run || receipt.target != target) return;
        }
      }
      _state = DemoState.completed;
      _record(EventKind.completed, EventSource.demo, '演示完成', runId: run);
    } finally {
      if (run == _run) {
        _run = null;
        if (_state == DemoState.running) {
          _state = DemoState.failed;
          _record(
            EventKind.failed,
            EventSource.system,
            '步骤未完成，请检查当前状态',
            runId: run,
          );
        }
      }
    }
  }

  Future<void>? _closing;
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    _interrupt(ObservationResult.closed);
    await Future.wait<void>([
      _events.close(),
      if (_release != null) _release(),
    ]);
  }
}
