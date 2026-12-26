import 'dart:async';
import 'dart:convert';

import 'package:a2ui_core/a2ui_core.dart' as a2ui;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_forge_app/shared/genui/model_source.dart';
import 'package:flutter_forge_app/shared/genui/session_core.dart';

/// Minimal concrete session: records applied messages instead of rendering,
/// so the core's run machinery is exercised without a surface catalog.
class CoreTestSession extends GenuiSessionCore {
  CoreTestSession(
    WorkbenchSource? source, {
    super.recordLimit,
    this.silentEmptyPrompt = false,
    this.maxGeneratedChars = 48000,
  }) : _source = source;

  final WorkbenchSource? _source;

  @override
  final bool silentEmptyPrompt;
  @override
  final int maxGeneratedChars;

  final applied = <String>[];
  String? startedPrompt;
  String? successPrompt;
  int? successCount;
  int cancelCount = 0;

  @override
  WorkbenchSource? get activeSource => _source;

  @override
  String? submitGuard(String prompt) =>
      prompt.isEmpty || prompt.contains('deny') ? 'guard 拒绝了该问题' : null;

  @override
  WorkbenchRequest buildRequest(String prompt) => WorkbenchRequest(
    prompt: prompt,
    snapshot: const {},
    components: const [],
    systemPrompt: 'core-test',
  );

  @override
  void applyStreamMessage(a2ui.A2uiMessage message) {
    if (message is a2ui.UpdateComponentsMessage &&
        message.components.any((component) => component['id'] == 'bad')) {
      throw const FormatException('无效组件');
    }
    applied.add(
      message is a2ui.CreateSurfaceMessage
          ? 'create:${message.catalogId}'
          : 'update:${(message as a2ui.UpdateComponentsMessage).components.length}',
    );
  }

  @override
  String get fallbackError => '兜底错误';

  @override
  void onRunStarted(String prompt) => startedPrompt = prompt;

  @override
  void onSuccess(String prompt, int appliedMessages) {
    successPrompt = prompt;
    successCount = appliedMessages;
  }

  @override
  void onCancelled() => cancelCount++;
}

class ScriptSource implements WorkbenchSource {
  ScriptSource(this.lines);
  final List<String> lines;
  int calls = 0;

  @override
  String get label => 'script';
  @override
  bool get isReplay => true;
  @override
  void dispose() {}

  @override
  Stream<String> generate(WorkbenchRequest request, CancelToken token) async* {
    calls++;
    for (final line in lines) {
      yield line;
    }
  }
}

class HeldSource implements WorkbenchSource {
  final streams = <StreamController<String>>[];

  @override
  String get label => 'held';
  @override
  bool get isReplay => false;
  @override
  void dispose() {}

  @override
  Stream<String> generate(WorkbenchRequest request, CancelToken token) {
    final stream = StreamController<String>();
    streams.add(stream);
    return stream.stream;
  }
}

String envelope(String operation, Map<String, Object?> body) => jsonEncode({
  'version': 'v0.9',
  operation: {'surfaceId': 'core-test', ...body},
});

const createLine =
    '{"version":"v0.9","createSurface":{"surfaceId":"core-test","catalogId":"cat"}}';
String updateLine(int count) => envelope('updateComponents', {
  'components': [
    for (var i = 0; i < count; i++) {'id': 'c$i', 'component': 'Note'},
  ],
});

void main() {
  test(
    'cancel detaches a silent source and cannot release its replacement',
    () async {
      final source = HeldSource();
      final session = CoreTestSession(source);
      addTearDown(session.dispose);
      final first = session.submit('first');
      final old = source.streams.single;
      addTearDown(old.close);
      await pumpEventQueue();
      expect(old.hasListener, isTrue);
      session.cancel();
      final second = session.submit('second');
      final current = source.streams.last;
      addTearDown(current.close);
      await pumpEventQueue();
      expect(old.hasListener, isFalse);
      await first.timeout(const Duration(seconds: 1));
      expect(session.busy, isTrue);
      expect(current.hasListener, isTrue);
      current.add(createLine);
      await current.close();
      await second;
      expect(session.successPrompt, 'second');
      expect(session.applied, ['create:cat']);
    },
  );

  test(
    'dispose releases a silent response without waiting for a last chunk',
    () async {
      final source = HeldSource();
      final session = CoreTestSession(source);
      final pending = session.submit('stream');
      final stream = source.streams.single;
      addTearDown(stream.close);
      await pumpEventQueue();
      session.dispose();
      await pumpEventQueue();
      expect(stream.hasListener, isFalse);
      await pending.timeout(const Duration(seconds: 1));
      expect(session.busy, isFalse);
    },
  );

  test(
    'guard rejection reports the message and never opens the stream',
    () async {
      final source = ScriptSource([createLine]);
      final session = CoreTestSession(source);
      addTearDown(session.dispose);
      await session.submit('deny this');
      expect(session.error, 'guard 拒绝了该问题');
      expect(session.busy, isFalse);
      expect(source.calls, 0);
      expect(session.startedPrompt, isNull);
    },
  );

  test(
    'a run without a transport fails safe after the guard accepts',
    () async {
      final session = CoreTestSession(null);
      addTearDown(session.dispose);
      await session.submit('hello');
      expect(session.error, '兜底错误');
      expect(session.startedPrompt, isNull, reason: '失败发生在 run 开始之前');
      expect(session.busy, isFalse);
    },
  );

  test('empty prompt is silent only when the session opts in', () async {
    final reporting = CoreTestSession(ScriptSource([createLine]));
    addTearDown(reporting.dispose);
    await reporting.submit('   ');
    expect(reporting.error, 'guard 拒绝了该问题');
    expect(reporting.startedPrompt, isNull);

    final silent = CoreTestSession(
      ScriptSource([createLine]),
      silentEmptyPrompt: true,
    );
    addTearDown(silent.dispose);
    await silent.submit('   ');
    expect(silent.error, isNull);
    expect(silent.startedPrompt, isNull);
  });

  test('whitespace-only response reports the empty-result message', () async {
    final session = CoreTestSession(ScriptSource(['   \n']));
    addTearDown(session.dispose);
    await session.submit('hello');
    expect(session.error, '没有收到推荐界面');
    expect(session.successCount, isNull);
  });

  test('plain text leak reports the protocol error', () async {
    final session = CoreTestSession(ScriptSource(['普通文本\n']));
    addTearDown(session.dispose);
    await session.submit('hello');
    expect(session.error, '响应不是完整的界面协议');
  });

  test('generation budget throws the overflow message', () async {
    final session = CoreTestSession(
      ScriptSource([updateLine(1)]),
      maxGeneratedChars: 50,
    );
    addTearDown(session.dispose);
    await session.submit('hello');
    expect(session.error, '生成内容过长');
    expect(session.applied, isEmpty);
  });

  test(
    'progressive apply keeps earlier messages when the tail is invalid',
    () async {
      final session = CoreTestSession(
        ScriptSource([
          createLine,
          updateLine(1),
          envelope('updateComponents', {
            'components': [
              {'id': 'bad', 'component': 'Note'},
            ],
          }),
        ]),
      );
      addTearDown(session.dispose);
      await session.submit('hello');
      expect(session.error, '无效组件');
      expect(session.applied, ['create:cat', 'update:1']);
      expect(session.successCount, isNull);
      expect(session.busy, isFalse);
    },
  );

  test('onSuccess receives the prompt and applied message count', () async {
    final session = CoreTestSession(ScriptSource([createLine, updateLine(2)]));
    addTearDown(session.dispose);
    await session.submit('  hello  ');
    expect(session.error, isNull);
    expect(session.startedPrompt, 'hello');
    expect(session.successPrompt, 'hello');
    expect(session.successCount, 2);
  });

  test('cancel bumps the epoch so late stream events are dropped', () async {
    final source = HeldSource();
    final session = CoreTestSession(source);
    final pending = session.submit('hello');
    expect(session.busy, isTrue);
    session.cancel();
    expect(session.cancelCount, 1);
    expect(session.busy, isFalse);
    source.streams.single.add(createLine);
    await source.streams.single.close();
    await pending;
    expect(session.applied, isEmpty);
    expect(session.error, isNull);
    session.dispose();
  });

  test('records truncate entries and stay bounded by recordLimit', () async {
    final session = CoreTestSession(ScriptSource([createLine]), recordLimit: 3);
    addTearDown(session.dispose);
    session.addRecord('a' * 5000);
    expect(session.records.single, '${'a' * 4000}…');
    session.addRecord('second');
    session.addRecord('third');
    session.addRecord('fourth');
    expect(session.records.length, 3);
    expect(session.records.first, 'second');
    expect(session.records.last, 'fourth');
  });

  test('non-protocol failures keep the fallback message', () async {
    final session = CoreTestSession(HeldSource());
    addTearDown(session.dispose);
    expect(session.describeError(const FormatException('格式')), '格式');
    expect(
      session.describeError(
        DioException(requestOptions: RequestOptions(path: '/')),
      ),
      '兜底错误',
    );
  });

  test(
    'cancelling mid-stream keeps the applied prefix and drops the tail',
    () async {
      final source = HeldSource();
      final session = CoreTestSession(source);
      final pending = session.submit('hello');
      source.streams.single.add(createLine);
      await pumpEventQueue();
      session.cancel();
      source.streams.single
        ..add(updateLine(2))
        ..addError(StateError('late failure'));
      await source.streams.single.close();
      await pending;

      expect(session.applied, ['create:cat']);
      expect(session.cancelCount, 1);
      expect(session.error, isNull);
      expect(session.busy, isFalse);
    },
  );

  test('a source failure mid-stream keeps the applied prefix', () async {
    final source = HeldSource();
    final session = CoreTestSession(source);
    final pending = session.submit('hello');
    source.streams.single
      ..add(createLine)
      ..add(updateLine(1));
    await pumpEventQueue();
    source.streams.single.addError(StateError('bridge died'));
    await source.streams.single.close();
    await pending;

    expect(session.applied, ['create:cat', 'update:1']);
    expect(session.error, '兜底错误');
    expect(session.busy, isFalse);
  });

  test('dispose mid-run freezes applied state without throwing', () async {
    final source = HeldSource();
    final session = CoreTestSession(source);
    final pending = session.submit('hello');
    source.streams.single.add(createLine);
    await pumpEventQueue();
    session.dispose();
    source.streams.single
      ..add(updateLine(2))
      ..addError(StateError('after dispose'));
    await source.streams.single.close();
    await pending;

    expect(session.disposed, isTrue);
    expect(session.applied, ['create:cat']);
    expect(session.error, isNull);
  });

  test('a submit after cancel runs a fresh epoch to success', () async {
    final held = HeldSource();
    final session = CoreTestSession(held);
    final first = session.submit('hello');
    session.cancel();
    await held.streams.single.close();
    await first;
    expect(session.applied, isEmpty);

    held.streams.add(StreamController<String>());
    // The second submit creates its own controller; feed THAT stream.
    final second = session.submit('again');
    held.streams.last
      ..add(createLine)
      ..add(updateLine(3));
    await held.streams.last.close();
    await second;

    expect(session.error, isNull);
    expect(session.successCount, 2);
    expect(session.applied, ['create:cat', 'update:3']);
  });

  test(
    'non-local plaintext endpoints are rejected before any request',
    () async {
      final source = OpenAiWorkbenchSource(
        endpoint: Uri.parse('http://insecure.example.com/v1/chat/completions'),
        model: 'test-model',
        token: 'token',
      );
      addTearDown(source.dispose);
      await expectLater(
        source
            .generate(
              const WorkbenchRequest(
                prompt: 'q',
                snapshot: {},
                components: [],
                systemPrompt: 's',
              ),
              CancelToken(),
            )
            .drain<void>(),
        throwsFormatException,
      );
    },
  );
}
