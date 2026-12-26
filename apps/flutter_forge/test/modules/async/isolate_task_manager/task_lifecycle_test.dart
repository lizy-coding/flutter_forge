import 'dart:async';
import 'dart:isolate';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_forge_app/modules/async/isolate_task_manager/task_manager.dart';

void idleWorker(dynamic _) {
  ReceivePort();
}

void main() {
  test('T2-02 worker port cannot update a peer or rewind progress', () async {
    final ports = <SendPort>[];
    final changes = <(int, int)>[];
    final complete = <int>[];
    final finished = Completer<void>();
    final workers = <Isolate>[];
    final manager = TaskManager(
      spawn: (_, message) async {
        ports.add(message['sendPort'] as SendPort);
        return workers[ports.length - 1];
      },
      onTaskUpdate: (task) => changes.add((task.id, task.progress)),
      onTaskComplete: (task) {
        complete.add(task.id);
        if (!finished.isCompleted) finished.complete();
      },
    );
    addTearDown(() {
      manager.dispose();
      for (final worker in workers) {
        worker.kill(priority: Isolate.immediate);
      }
    });
    workers.add(await Isolate.spawn(idleWorker, null, paused: true));
    workers.add(await Isolate.spawn(idleWorker, null, paused: true));
    final a = manager.startNewTask();
    final b = manager.startNewTask();
    // One port, FIFO. The final valid message is the barrier for this sequence.
    for (final (id, progress) in [
      (a.id, 40),
      (a.id, 40),
      (a.id, 15),
      (b.id, 90),
      (a.id, 80),
      (a.id, 100),
    ]) {
      ports.first.send({
        'taskId': id,
        'progress': progress,
        'completed': progress == 100,
      });
    }
    await finished.future.timeout(const Duration(seconds: 3));
    expect(changes, [(a.id, 40), (a.id, 80), (a.id, 100)]);
    expect(complete, [a.id]);
    expect(b.progress, 0);
  });

  test('a task stopped while spawn is pending kills the late handle', () async {
    final exited = ReceivePort();
    final worker = await Isolate.spawn(
      idleWorker,
      null,
      paused: true,
      onExit: exited.sendPort,
    );
    final gate = Completer<Isolate>();
    var updates = 0;
    final manager = TaskManager(
      spawn: (_, __) => gate.future,
      onTaskUpdate: (_) => updates++,
    );
    try {
      final task = manager.startNewTask();
      manager.stopTask(task);
      final exit = exited.first;
      gate.complete(worker);
      await exit.timeout(const Duration(seconds: 2));
      expect(manager.tasks, isEmpty);
      expect(task.isolate, isNull);
      expect(task.receivePort, isNull);
      expect(updates, 0);
    } finally {
      manager.dispose();
      worker.kill(priority: Isolate.immediate);
      exited.close();
    }
  });

  test('completed tasks release ports and their worker exactly once', () async {
    final exited = ReceivePort();
    final worker = await Isolate.spawn(
      idleWorker,
      null,
      paused: true,
      onExit: exited.sendPort,
    );
    final completed = Completer<Task>();
    var completions = 0;
    final manager = TaskManager(
      spawn: (_, message) async {
        final port = message['sendPort'] as SendPort;
        port.send({
          'taskId': message['taskId'],
          'progress': 100,
          'completed': true,
        });
        port.send({
          'taskId': message['taskId'],
          'progress': 100,
          'completed': true,
        });
        return worker;
      },
      onTaskComplete: (task) {
        completions++;
        if (!completed.isCompleted) completed.complete(task);
      },
    );
    try {
      manager.startNewTask();
      final task = await completed.future.timeout(const Duration(seconds: 2));
      await exited.first.timeout(const Duration(seconds: 2));
      expect(task.isCompleted, isTrue);
      expect(task.isolate, isNull);
      expect(task.receivePort, isNull);
      expect(task.subscription, isNull);
      expect(completions, 1);
    } finally {
      manager.dispose();
      worker.kill(priority: Isolate.immediate);
      exited.close();
    }
  });

  test('spawn failures release resources and remain visible', () async {
    final changed = Completer<Task>();
    final manager = TaskManager(
      spawn: (_, __) async => throw StateError('spawn unavailable'),
      onTaskUpdate: changed.complete,
    );
    final task = manager.startNewTask();
    await changed.future;
    expect(task.error, contains('spawn unavailable'));
    expect(task.receivePort, isNull);
    manager.dispose();
    expect(manager.startNewTask, throwsStateError);
  });
}
