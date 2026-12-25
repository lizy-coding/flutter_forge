import 'dart:async';
import 'dart:isolate';

enum ComputeMode {
  main('主 Isolate'),
  worker('独立 Isolate');

  const ComputeMode(this.label);
  final String label;
}

typedef WorkerSpawn =
    Future<Isolate> Function(SendPort output, SendPort errors);
typedef Batch = ({int completed, int primes, int micros});
typedef _Request = ({SendPort output, int limit, int rounds});

/// Both lanes run exactly this workload. The count is consumed by the UI,
/// avoiding an artificial math loop whose result a compiler can discard.
int countPrimes(int limit) {
  var count = limit >= 2 ? 1 : 0;
  for (var candidate = 3; candidate <= limit; candidate += 2) {
    var prime = true;
    for (var divisor = 3; divisor * divisor <= candidate; divisor += 2) {
      if (candidate % divisor == 0) {
        prime = false;
        break;
      }
    }
    if (prime) count++;
  }
  return count;
}

Batch _measure(int index, int limit) {
  final timer = Stopwatch()..start();
  final primes = countPrimes(limit);
  timer.stop();
  return (completed: index, primes: primes, micros: timer.elapsedMicroseconds);
}

void _worker(_Request request) {
  for (var index = 1; index <= request.rounds; index++) {
    request.output.send(_measure(index, request.limit));
  }
}

/// A fresh handle per attempt. No callback outlives its own generation.
/// Main-isolate cancellation is cooperative between CPU batches.
class PrimeJob {
  PrimeJob({required this.limit, required this.rounds, this.spawn});
  final int limit;
  final int rounds;
  final WorkerSpawn? spawn;
  final _updates = StreamController<Batch>();
  Timer? _next;
  ReceivePort? _port;
  StreamSubscription<dynamic>? _listener;
  Isolate? _workerHandle;
  Future<void>? _cleanup;
  bool _started = false;
  bool _stopped = false;

  Stream<Batch> start(ComputeMode mode) {
    if (_started || _stopped) throw StateError('计算句柄不可复用');
    _started = true;
    if (mode == ComputeMode.main) {
      _next = Timer(Duration.zero, () => _main(1));
    } else {
      unawaited(_spawn());
    }
    return _updates.stream;
  }

  void _main(int index) {
    if (_stopped) return;
    try {
      _updates.add(_measure(index, limit));
      if (index == rounds) {
        unawaited(cancel());
      } else {
        _next = Timer(Duration.zero, () => _main(index + 1));
      }
    } catch (error) {
      _fail(error);
    }
  }

  Future<void> _spawn() async {
    final port = _port = ReceivePort();
    // Progress, fatal errors and exit use one port. Exit is only successful
    // after every expected batch has been checked by the owning session.
    _listener = port.listen((message) {
      if (_stopped) return;
      if (message is Batch) {
        _updates.add(message);
      } else if (message == null) {
        unawaited(cancel());
      } else {
        _fail(StateError('后台计算异常退出'));
      }
    });
    try {
      final handle =
          await (spawn?.call(port.sendPort, port.sendPort) ??
              Isolate.spawn<_Request>(
                _worker,
                (output: port.sendPort, limit: limit, rounds: rounds),
                onError: port.sendPort,
                onExit: port.sendPort,
                errorsAreFatal: true,
              ));
      if (_stopped) {
        handle.kill(priority: Isolate.immediate);
      } else {
        _workerHandle = handle;
      }
    } catch (error) {
      _fail(error);
    }
  }

  void _fail(Object error) {
    if (_stopped) return;
    _updates.addError(error);
    unawaited(cancel());
  }

  Future<void> cancel() => _cleanup ??= _close();

  Future<void> _close() async {
    _stopped = true;
    _next?.cancel();
    _workerHandle?.kill(priority: Isolate.immediate);
    _port?.close();
    await _listener?.cancel();
    await _updates.close();
  }
}
