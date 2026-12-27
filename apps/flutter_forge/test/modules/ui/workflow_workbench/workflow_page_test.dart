import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_forge_app/shared/table/scroll_table.dart';
import 'package:flutter_forge_app/shared/workflows/hub_client.dart';
import 'package:flutter_forge_app/modules/ui/workflow_workbench/offline_workflow_page.dart';
import 'package:flutter_forge_app/modules/ui/workflow_workbench/workflow_page.dart';
import 'package:flutter_forge_app/modules/ui/workflow_workbench/workflow_session.dart';

const flow = <String, dynamic>{
  'id': 'articles.explore',
  'version': 1,
  'inputSchema': {
    'properties': {
      'query': {
        'type': 'string',
        'title': '筛选词',
        'default': '',
        'maxLength': 80,
      },
      'page': {
        'type': 'integer',
        'title': '页码',
        'default': 1,
        'minimum': 1,
        'maximum': 20,
      },
    },
  },
};

class FakeHub extends WorkflowHubClient {
  FakeHub()
    : super(endpoint: Uri.parse('http://127.0.0.1:8768'), token: 'test');
  @override
  Future<Map<String, dynamic>> workflows() async => {
    'workflows': [flow],
  };
  @override
  Future<void> register(
    String executor,
    List<Map<String, Object>> capabilities,
  ) async {}
  @override
  Future<Map<String, dynamic>> claim(String executor) async => {};
  @override
  Future<List<Map<String, dynamic>>> history(String executor) async => [];
  @override
  Future<Map<String, dynamic>> create(
    String executor,
    String key,
    Map<String, dynamic> definition,
    Map<String, dynamic> inputs, {
    String? retryOf,
  }) async => {
    'id': 'demo-run',
    'state': 'succeeded',
    'events': [],
    'result': {
      'columns': ['ID', '标题', '作者'],
      'rows': [
        ['1', '示例文章', 'admin'],
      ],
    },
  };
}

class ExpiredHub extends FakeHub {
  @override
  Future<Map<String, dynamic>> create(
    String executor,
    String key,
    Map<String, dynamic> definition,
    Map<String, dynamic> inputs, {
    String? retryOf,
  }) async => {'id': 'expired-run', 'state': 'queued', 'events': []};

  @override
  Future<Map<String, dynamic>> run(String id) async => {
    'id': id,
    'state': 'failed',
    'events': [
      {'seq': 1, 'kind': 'failed'},
    ],
    'error': 'queue expired',
  };
}

// Polling sees A1's cancellation before the original cancel RPC returns.
class _RetryHub extends FakeHub {
  final cancellation = Completer<Map<String, dynamic>>();
  final queries = <String>[];
  final cancelled = <String>[];
  bool completed = false;

  @override
  Future<Map<String, dynamic>> create(
    String executor,
    String key,
    Map<String, dynamic> definition,
    Map<String, dynamic> inputs, {
    String? retryOf,
  }) async {
    queries.add(inputs['query'] as String);
    return run('A${queries.length}');
  }

  @override
  Future<Map<String, dynamic>> run(String id) async => {
    'id': id,
    'events': [],
    'state': cancelled.contains(id)
        ? 'cancelled'
        : completed
        ? 'succeeded'
        : 'running',
    if (completed && !cancelled.contains(id))
      'result': {
        'columns': ['标题'],
        'rows': [
          ['$id 最新结果'],
        ],
      },
  };

  @override
  Future<Map<String, dynamic>> cancel(String id) {
    cancelled.add(id);
    return cancellation.future;
  }
}

class _ClaimHub extends _RetryHub {
  final claiming = Completer<void>();
  final lease = Completer<Map<String, dynamic>>();
  final firstStep = Completer<void>();
  final emitted = <String>[];

  void deliverFirstLease() {
    lease.complete({
      'id': 'A1',
      'state': 'running',
      'events': [],
      'leaseToken': 'test-only',
      'definition': offlineArticleWorkflow,
      'inputs': {
        'query': queries.first,
        'page': 1,
        'pageSize': 1,
        'delayMs': 0,
        'simulateFailure': false,
      },
    });
  }

  @override
  Future<Map<String, dynamic>> claim(String executor) async {
    if (queries.isEmpty || claiming.isCompleted) return {};
    claiming.complete();
    return lease.future;
  }

  @override
  Future<Map<String, dynamic>> event(
    String id,
    String executor,
    String lease,
    String key,
    Map<String, dynamic> value,
  ) async {
    emitted.add(id);
    await firstStep.future;
    return {
      'id': id,
      'state': value['kind'] == 'succeeded' ? 'succeeded' : 'running',
      'events': [],
      if (value['result'] != null) 'result': value['result'],
    };
  }
}

void main() {
  test(
    'a delayed lease cannot revive A1 after cancellation and retry',
    () async {
      final session = WorkflowSession();
      final hub = _ClaimHub();
      addTearDown(session.dispose);
      await session.connect(hub);
      session.parameter('query', 'admin');
      final starting = session.submit();
      await hub.claiming.future;
      final cancelling = session.cancel();
      hub.cancellation.complete(await hub.run('A1'));
      await cancelling;
      expect(session.state, 'cancelled');
      hub.completed = true;
      await session.submit();
      expect(hub.queries, ['admin', 'admin']);
      expect(session.current?['id'], 'A2');
      hub.deliverFirstLease();
      await starting;
      hub.firstStep.complete();
      expect(session.current?['id'], 'A2');
      expect(session.state, 'succeeded');
      expect(hub.emitted, isEmpty);
      expect(session.busy, isFalse);
    },
  );

  test(
    'claiming the same run preserves its outstanding cancellation error',
    () async {
      final session = WorkflowSession();
      final hub = _ClaimHub();
      addTearDown(session.dispose);
      await session.connect(hub);
      final starting = session.submit();
      await hub.claiming.future;
      final cancelling = session.cancel();
      hub.deliverFirstLease();
      await starting;
      hub.cancellation.completeError(const FormatException('cancel failed'));
      await cancelling;
      final finished = Completer<void>();
      session.addListener(() {
        if (!session.busy && !finished.isCompleted) finished.complete();
      });
      hub.firstStep.complete();
      expect(session.current?['id'], 'A1');
      expect(session.error, 'cancel failed');
      await finished.future.timeout(const Duration(seconds: 3));
      expect(session.state, 'succeeded');
      expect(session.current?['result']['rows'], hasLength(1));
    },
  );

  for (final finishFirst in [false, true]) {
    testWidgets(
      'same query retry keeps A2 ${finishFirst ? 'result' : 'loading'} on late A1 cancellation',
      (tester) async {
        final hub = _RetryHub();
        final session = WorkflowSession(executorId: 'same-query');
        addTearDown(session.dispose);
        await session.connect(hub);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: WorkflowPage(session: session)),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('workflow-input-1-query')),
          'admin',
        );
        Future<void> tap(String label) async {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pump();
          await tester.pump();
        }

        await tap('运行流程');
        await tap('取消运行');
        expect(hub.cancelled, ['A1']);
        await tap('刷新 Hub 记录');
        expect(session.state, 'cancelled');
        hub.completed = finishFirst;
        await tap('重试当前参数（新运行）');
        expect(hub.queries, ['admin', 'admin']);
        expect(session.current?['id'], 'A2');
        expect(session.busy, !finishFirst);
        hub.cancellation.complete(await hub.run('A1'));
        await tester.pump();
        await tester.pump();
        expect(session.current?['id'], 'A2');
        if (!finishFirst) {
          expect(find.byType(LinearProgressIndicator), findsOneWidget);
          hub.completed = true;
          await tap('刷新 Hub 记录');
        }
        expect(find.text('A2 最新结果'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  test('idle polling reconciles a queued run expired by Hub', () async {
    final session = WorkflowSession(executorId: 'expiry-test');
    await session.connect(ExpiredHub());
    await session.submit();
    expect(session.state, 'failed');
    expect(session.busy, isFalse);
    session.dispose();
  });
  testWidgets('schema inputs and shared table work at 360dp with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = WorkflowSession(executorId: 'test');
    await session.connect(FakeHub());
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: Scaffold(body: WorkflowPage(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('workflow-input-1-query')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('workflow-input-1-query')),
      'admin',
    );
    await tester.pump();
    expect(session.inputs['query'], 'admin');
    await tester.runAsync(session.submit);
    await tester.pumpAndSettle();
    expect(find.byType(ScrollTable), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
    await tester.pump(const Duration(seconds: 1));
  });
}
