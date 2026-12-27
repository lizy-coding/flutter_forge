import 'dart:async';

import 'package:flutter_forge_app/modules/ui/workflow_workbench/workflow_session.dart';
import 'package:flutter_forge_app/shared/workflows/hub_client.dart';
import 'package:flutter_test/flutter_test.dart';

const flow = <String, dynamic>{
  'id': 'articles.explore',
  'version': 1,
  'inputSchema': {
    'properties': {
      'query': {'type': 'string', 'default': ''},
      'page': {'type': 'integer', 'default': 1},
    },
  },
};

class StubHub extends WorkflowHubClient {
  StubHub({this.workflowsPayload})
    : super(endpoint: Uri.parse('http://127.0.0.1:8768'), token: 'test');

  final Map<String, dynamic>? workflowsPayload;
  bool closed = false;
  int registrations = 0;

  @override
  Future<Map<String, dynamic>> workflows() async =>
      workflowsPayload ??
      {
        'workflows': [flow],
      };
  @override
  Future<void> register(
    String executor,
    List<Map<String, Object>> capabilities,
  ) async {
    registrations++;
  }

  @override
  Future<Map<String, dynamic>> claim(String executor) async => {};
  @override
  Future<List<Map<String, dynamic>>> history(String executor) async => [];
  @override
  void close() {
    closed = true;
    super.close();
  }
}

class _DelayedHub extends StubHub {
  final creation = Completer<Map<String, dynamic>>();
  bool holdCreate = false;
  bool holdRetry = false;
  final lookups = <Completer<Map<String, dynamic>>>[];
  final firstLookup = Completer<void>();
  final queries = <String>[];
  final cancelled = <String>[];

  @override
  Future<Map<String, dynamic>> create(
    String executor,
    String key,
    Map<String, dynamic> definition,
    Map<String, dynamic> inputs, {
    String? retryOf,
  }) async {
    queries.add(inputs['query'] as String);
    if (holdCreate) return creation.future;
    return {
      'id': 'A${queries.length}',
      'state': queries.length == 1 || holdRetry ? 'running' : 'succeeded',
      'events': [],
    };
  }

  @override
  Future<Map<String, dynamic>> run(String id) {
    final response = Completer<Map<String, dynamic>>();
    lookups.add(response);
    if (!firstLookup.isCompleted) firstLookup.complete();
    return response.future;
  }

  @override
  Future<Map<String, dynamic>> cancel(String id) async {
    cancelled.add(id);
    return {'id': id, 'state': 'cancelled', 'events': []};
  }
}

void main() {
  test('a missing input schema never replaces a usable connection', () async {
    final session = WorkflowSession();
    addTearDown(session.dispose);
    final original = StubHub();
    await session.connect(original);
    session.parameter('query', 'A');
    final invalid = StubHub(
      workflowsPayload: {
        'workflows': [
          {'id': 'articles.explore', 'version': 1},
        ],
      },
    );
    await session.connect(invalid);
    expect(invalid.closed, isTrue);
    expect(invalid.registrations, 0);
    expect(original.closed, isFalse);
    expect(session.definition, flow);
    expect(session.inputs['query'], 'A');
    expect(session.error, isNotNull);
    await session.connect(StubHub());
    expect(session.error, isNull);
    expect(original.closed, isTrue);
  });

  test('a missing lease does not leave a phantom execution', () async {
    final session = WorkflowSession();
    addTearDown(session.dispose);
    final hub = _MissingLeaseHub();
    await session.connect(hub);
    expect(session.busy, isFalse);
    expect(session.current, isNull);
    expect(session.error, isNotNull);
    await session.connect(StubHub());
    expect(session.error, isNull);
    expect(hub.closed, isTrue);
  });

  test('a failed create clears its cancellation intent before retry', () async {
    final hub = _DelayedHub()..holdCreate = true;
    final session = WorkflowSession();
    addTearDown(session.dispose);
    await session.connect(hub);
    final pending = session.submit();
    await session.cancel();
    hub.creation.completeError(const FormatException('create failed'));
    await pending;
    expect(session.busy, isFalse);
    expect(session.error, 'create failed');
    hub
      ..holdCreate = false
      ..holdRetry = true;
    final retry = session.submit();
    await pumpEventQueue();
    expect(hub.cancelled, isEmpty);
    expect(session.busy, isTrue);
    hub.lookups.single.complete({
      'id': 'A2',
      'state': 'succeeded',
      'events': [],
    });
    await retry;
    expect(session.state, 'succeeded');
    expect(session.error, isNull);
  });

  test(
    'closing during discovery cannot register a second executor after reopening',
    () async {
      final old = StubHub();
      final first = WorkflowSession(executorId: 'reader');
      final connecting = first.connect(old);
      first.dispose();
      final next = StubHub();
      final reopened = WorkflowSession(executorId: 'reader');
      addTearDown(reopened.dispose);
      await reopened.connect(next);
      await connecting;
      expect(old.registrations, 0);
      expect(old.closed, isTrue);
      expect(next.registrations, 1);
      expect(reopened.connected, isTrue);
    },
  );

  test('A1 poll cleanup cannot block or release the A2 poll', () async {
    final hub = _DelayedHub()..holdRetry = true;
    final session = WorkflowSession();
    addTearDown(session.dispose);
    await session.connect(hub);
    session.parameter('query', 'A');
    final first = session.submit();
    await hub.firstLookup.future;
    await session.cancel();
    final second = session.submit();
    await pumpEventQueue();
    expect(hub.lookups, hasLength(2));
    hub.lookups.first.completeError(const FormatException('A1 failed'));
    await first;
    final refresh = session.poll();
    await pumpEventQueue();
    expect(hub.lookups, hasLength(2));
    expect(session.busy, isTrue);
    expect(session.error, isNull);
    hub.lookups.last.complete({'id': 'A2', 'state': 'succeeded', 'events': []});
    await Future.wait([second, refresh]);
    expect(session.state, 'succeeded');
    expect(session.busy, isFalse);
  });

  test('a delayed status cannot reopen a confirmed cancellation', () async {
    final hub = _DelayedHub();
    final session = WorkflowSession();
    addTearDown(session.dispose);
    await session.connect(hub);
    final running = session.submit();
    await hub.firstLookup.future;
    await session.cancel();
    expect(session.state, 'cancelled');
    hub.lookups.single.complete({'id': 'A1', 'state': 'running', 'events': []});
    await running;
    expect(session.state, 'cancelled');
    expect(session.busy, isFalse);
  });

  for (final close in [false, true]) {
    test(
      'during creation ${close ? 'close' : 'cancel'} never targets the previous run',
      () async {
        final hub = _DelayedHub()..holdCreate = true;
        final session = WorkflowSession();
        await session.connect(hub);
        final history = session.select('old');
        hub.lookups.single.complete({
          'id': 'old',
          'state': 'succeeded',
          'events': [],
        });
        await history;
        final pending = session.submit();
        if (close) {
          session.dispose();
        } else {
          addTearDown(session.dispose);
          await session.cancel();
        }
        expect(hub.cancelled, isEmpty);
        hub.creation.complete({'id': 'new', 'state': 'queued', 'events': []});
        await pending;
        if (close) {
          expect(hub.closed, isTrue);
          expect(session.current?['id'], 'old');
          expect(hub.cancelled, isEmpty);
        } else {
          expect(hub.cancelled, ['new']);
          expect(session.state, 'cancelled');
          expect(session.busy, isFalse);
        }
      },
    );
  }

  for (final error in [false, true]) {
    test(
      'late poll ${error ? 'error' : 'result'} cannot undo a same-query retry',
      () async {
        final hub = _DelayedHub();
        final session = WorkflowSession();
        addTearDown(session.dispose);
        await session.connect(hub);
        session.parameter('query', 'A');
        final first = session.submit();
        await hub.firstLookup.future;
        await session.cancel();
        expect(session.state, 'cancelled');
        await session.submit();
        expect(hub.queries, ['A', 'A']);
        expect(session.current?['id'], 'A2');
        if (error) {
          hub.lookups.single.completeError(const FormatException('A1 failed'));
        } else {
          hub.lookups.single.complete({
            'id': 'A1',
            'state': 'running',
            'events': [],
          });
        }
        await first;
        expect(session.current?['id'], 'A2');
        expect(session.busy, isFalse);
        expect(session.error, isNull);
      },
    );
  }

  test(
    'a newer lookup of the same history item wins, including errors',
    () async {
      final hub = _DelayedHub();
      final session = WorkflowSession();
      addTearDown(session.dispose);
      await session.connect(hub);
      final old = session.select('A');
      final latest = session.select('A');
      hub.lookups.last.complete({
        'id': 'A',
        'state': 'succeeded',
        'events': [],
      });
      await latest;
      hub.lookups.first.completeError(const FormatException('late history'));
      await old;
      expect(session.state, 'succeeded');
      expect(session.error, isNull);
      final failing = session.select('A');
      hub.lookups.last.completeError(const FormatException('current history'));
      await failing;
      expect(session.error, 'current history');
      final retry = session.select('A');
      hub.lookups.last.complete({
        'id': 'A',
        'state': 'succeeded',
        'events': [],
      });
      await retry;
      expect(session.error, isNull);
    },
  );
  test('connect stores the definition and schema input defaults', () async {
    final session = WorkflowSession();
    addTearDown(session.dispose);
    await session.connect(StubHub());

    expect(session.connected, isTrue);
    expect(session.error, isNull);
    expect(session.definition?['id'], 'articles.explore');
    expect(session.inputs, {'query': '', 'page': 1});
    expect(session.state, 'idle');
    expect(session.busy, isFalse);
  });

  test('connect rejects hubs without the supported flow version', () async {
    final session = WorkflowSession();
    addTearDown(session.dispose);
    final hub = StubHub(workflowsPayload: {'workflows': []});
    await session.connect(hub);

    expect(session.connected, isFalse);
    expect(session.error, contains('文章流程版本'));
    expect(hub.closed, isTrue, reason: '被拒绝的连接必须关闭 hub');
  });

  test('dispose stops polling and disconnects cleanly', () async {
    final session = WorkflowSession();
    final hub = StubHub();
    await session.connect(hub);
    expect(session.connected, isTrue);
    session.dispose();
    expect(session.connected, isTrue, reason: 'dispose 不清引用，只停轮询');
  });
}

class _MissingLeaseHub extends StubHub {
  @override
  Future<Map<String, dynamic>> claim(String executor) async => {
    'id': 'A1',
    'state': 'running',
    'events': [],
  };
}
