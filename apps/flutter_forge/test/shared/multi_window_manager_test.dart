import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_forge_app/module_registry/module_category.dart';
import 'package:flutter_forge_app/shared/multi_window/multi_window_manager.dart';
import 'package:flutter_forge_app/shared/multi_window/mac_window.dart';
import 'package:flutter_forge_app/shared/multi_window/platform_support_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final stage in ['ready', 'show']) {
    test(
      'confirmed removal during first $stage cannot revive the window',
      () async {
        final platform = _FakeMultiWindowPlatform();
        final manager = MultiWindowManager.forTesting(platform);
        final reached = Completer<void>();
        final resume = Completer<void>();
        Future<void> hold(MultiWindowController _) {
          reached.complete();
          return resume.future;
        }

        if (stage == 'ready') {
          platform.beforeReady = hold;
        } else {
          platform.beforeShow = hold;
        }
        final opening = manager.createModuleWindow('/x');
        await reached.future;
        platform.windows.clear();
        expect(await manager.moduleWindows(), isEmpty);
        resume.complete();
        await expectLater(opening, throwsStateError);
        expect(platform.closedWindowIds, isEmpty);
        if (stage == 'ready') expect(platform.shownWindowIds, isEmpty);
        platform.beforeReady = null;
        platform.beforeShow = null;
        expect(await manager.createModuleWindow('/x'), 'created-2');
      },
    );
  }

  test(
    'five children exclude main, allow reuse and release on close',
    () async {
      final p = _FakeMultiWindowPlatform()
        ..windows.add(
          const MultiWindowController(
            windowId: 'main',
            arguments: '{"type":"main"}',
            nativeController: null,
          ),
        );
      final m = MultiWindowManager.forTesting(p);
      for (var i = 0; i < 5; i++) {
        await m.createModuleWindow('/$i');
      }
      expect(await m.createModuleWindow('/0'), 'created-1');
      await expectLater(
        m.createCategoryWindow(ModuleCategory.ui),
        throwsA(isA<FocusWindowLimitReached>()),
      );
      expect(p.createRequests, hasLength(5));
      await m.manageModuleWindow('created-1', close: true);
      expect(await m.createCategoryWindow(ModuleCategory.ui), 'created-6');
    },
  );

  test('simultaneous native creations cannot overbook five slots', () async {
    final gate = Completer<void>();
    final p = _FakeMultiWindowPlatform()
      ..beforeCreateWindow = (_) => gate.future;
    final m = MultiWindowManager.forTesting(p);
    final requests = List.generate(6, (i) async {
      try {
        await m.createModuleWindow('/$i');
        return true;
      } on FocusWindowLimitReached {
        return false;
      }
    });
    await Future<void>.delayed(Duration.zero);
    expect(p.createRequests, hasLength(5));
    gate.complete();
    expect((await Future.wait(requests)).where((ok) => ok), hasLength(5));
  });

  test(
    'timed out native request retains capacity until late cleanup',
    () async {
      final p = _FakeMultiWindowPlatform();
      final m = MultiWindowManager.forTesting(
        p,
        startupTimeout: const Duration(milliseconds: 30),
      );
      for (var i = 0; i < 4; i++) {
        await m.createModuleWindow('/$i');
      }
      final gate = Completer<void>();
      p.beforeCreateWindow = (_) => gate.future;
      await expectLater(
        m.createModuleWindow('/late'),
        throwsA(isA<TimeoutException>()),
      );
      await expectLater(
        m.createModuleWindow('/more'),
        throwsA(isA<FocusWindowLimitReached>()),
      );
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(await m.createModuleWindow('/more'), 'created-6');
    },
  );

  test(
    'Windows rejects module and legacy creation before native calls',
    () async {
      expect(supportsNativeFocusWindows('windows'), isFalse);
      expect(supportsNativeFocusWindows('macos'), isTrue);
      expect(supportsNativeFocusWindows('linux'), isTrue);
      final fake = _FakeMultiWindowPlatform();
      var reads = 0;
      fake.readWindows = () async {
        reads++;
        return [];
      };
      final manager = MultiWindowManager.forTesting(
        fake,
        enabled: supportsNativeFocusWindows('windows'),
      );
      await manager.initialize();
      expect(await manager.createModuleWindow('/tree-state'), isNull);
      expect(await manager.createCategoryWindow(ModuleCategory.ui), isNull);
      expect(await manager.moduleWindows(), isEmpty);
      await manager.manageModuleWindow('old', close: false);
      await manager.updateThemeSelection('theme');
      await manager.updateLocalePreference('en');
      expect(fake.createdWindowIds, isEmpty);
      expect(fake.shownWindowIds, isEmpty);
      expect(reads, 0);
    },
  );

  test(
    'module windows reuse by path and support targeted management',
    () async {
      final platform = _FakeMultiWindowPlatform();
      final manager = MultiWindowManager.forTesting(platform);

      final first = await manager.createModuleWindow(
        '/first',
        initialLocation: '/first/lesson',
      );
      final second = await manager.createModuleWindow('/second');
      expect(
        await manager.createModuleWindow(
          '/first',
          initialLocation: '/first/other',
        ),
        first,
      );
      expect(platform.createRequests, hasLength(2));
      final windows = await manager.moduleWindows();
      expect(
        windows.map((window) => window.windowId),
        unorderedEquals([first, second]),
      );
      final definition = MultiWindowManager.parseArguments(
        windows.firstWhere((window) => window.windowId == first).arguments,
      );
      expect(definition.initialLocation, '/first/lesson');

      await manager.manageModuleWindow(second!, close: false);
      expect(platform.shownWindowIds.last, second);
      await manager.manageModuleWindow(first!, close: true);
      expect(platform.closedWindowIds, [first]);
      expect((await manager.moduleWindows()).single.windowId, second);
    },
  );

  group('Trace Diagnose open lifecycle', () {
    late List<Map<String, Object>> events;
    late _FakeMultiWindowPlatform platform;
    late MultiWindowManager manager;

    void capture(Map<String, Object> event) {
      events.add(event);
      debugPrint(
        '[multi-window] ${jsonEncode({...event, 'synthetic': true, 'capture': 'flutter-test-fake-platform'})}',
      );
    }

    List<Map<String, Object>> getLifecycle() =>
        events.where((event) => event['operation'] == 'window_open').toList();

    void expectPair(String phase) {
      final lifecycle = getLifecycle();
      expect(lifecycle.map((event) => event['phase']), ['started', phase]);
      expect(lifecycle.first['sessionId'], lifecycle.last['sessionId']);
      expect(lifecycle.first['operationId'], lifecycle.last['operationId']);
      expect(lifecycle.first['modulePath'], '/tree-state');
      expect(lifecycle.last['elapsedMs'], isA<int>());
      expect(lifecycle.last, isNot(contains('error')));
      expect(lifecycle.last, isNot(contains('stackTrace')));
    }

    setUp(() {
      events = [];
      platform = _FakeMultiWindowPlatform();
      manager = MultiWindowManager.forTesting(
        platform,
        diagnosticSink: capture,
      );
    });

    test('creation and reuse have distinct paired attempt IDs', () async {
      final created = await manager.createModuleWindow('/tree-state');
      expectPair('succeeded');
      final firstId = getLifecycle().first['operationId'];
      events.clear();
      expect(await manager.createModuleWindow('/tree-state'), created);
      expectPair('succeeded');
      expect(getLifecycle().first['operationId'], isNot(firstId));
      expect(events[1]['operation'], 'reuse_window');
      expect(platform.createRequests, hasLength(1));
    });

    test('coalesced callers share one start and terminal', () async {
      final ready = Completer<void>();
      platform.beforeReady = (_) => ready.future;
      final first = manager.createModuleWindow('/tree-state');
      final second = manager.createModuleWindow('/tree-state');
      expect(identical(first, second), isTrue);
      ready.complete();
      expect(await Future.wait([first, second]), ['created-1', 'created-1']);
      expectPair('succeeded');
    });

    test('parallel modules keep independent operation identities', () async {
      await Future.wait([
        manager.createModuleWindow('/tree-state'),
        manager.createModuleWindow('/microtask'),
      ]);
      final lifecycle = getLifecycle();
      expect(lifecycle, hasLength(4));
      final starts = lifecycle.where((event) => event['phase'] == 'started');
      expect(starts.map((event) => event['operationId']).toSet(), hasLength(2));
      expect(starts.map((event) => event['sessionId']).toSet(), hasLength(1));
      for (final start in starts) {
        final end = lifecycle.singleWhere(
          (event) =>
              event['phase'] == 'succeeded' &&
              event['operationId'] == start['operationId'],
        );
        expect(end['modulePath'], start['modulePath']);
      }
    });

    test('pre-controller failure closes lifecycle and allows retry', () async {
      platform.failedCreateAttempts.add(1);
      await expectLater(
        manager.createModuleWindow('/tree-state'),
        throwsStateError,
      );
      expectPair('failed');
      expect(getLifecycle().last, isNot(contains('controllerId')));
      final firstId = getLifecycle().first['operationId'];
      events.clear();
      await manager.createModuleWindow('/tree-state');
      expectPair('succeeded');
      expect(getLifecycle().first['operationId'], isNot(firstId));
    });

    test('timeout comes from exception type, not error wording', () async {
      platform.beforeReady = (_) async =>
          throw StateError('timeout mentioned in message');
      await expectLater(
        manager.createModuleWindow('/tree-state'),
        throwsStateError,
      );
      expectPair('failed');
      events.clear();
      platform.beforeReady = (_) async =>
          throw TimeoutException('injected readiness timeout');
      await expectLater(
        manager.createModuleWindow('/tree-state'),
        throwsA(isA<TimeoutException>()),
      );
      expectPair('timed_out');
      expect(getLifecycle().last['errorType'], 'TimeoutException');
    });

    test('inventory errors before creation also receive a terminal', () async {
      platform.readWindows = () async =>
          throw StateError('injected inventory error');
      await expectLater(
        manager.createModuleWindow('/tree-state'),
        throwsStateError,
      );
      expectPair('failed');
      expect(platform.createRequests, isEmpty);
    });

    test('recoverable show failure ends with succeeded', () async {
      platform.windows.add(
        const MultiWindowController(
          windowId: 'stale',
          arguments: '{"type":"module","modulePath":"/tree-state"}',
          nativeController: null,
        ),
      );
      platform.failShowWindowIds.add('stale');
      await manager.createModuleWindow('/tree-state');
      expectPair('succeeded');
      expect(events.map((event) => event['operation']), [
        'window_open',
        'show_window_failed',
        'create_window',
        'window_open',
      ]);
    });

    test('diagnostic sink failures do not change window results', () async {
      manager = MultiWindowManager.forTesting(
        platform,
        diagnosticSink: (_) =>
            throw StateError('injected diagnostic sink failure'),
      );
      expect(await manager.createModuleWindow('/tree-state'), 'created-1');
      expect(await manager.createModuleWindow('/tree-state'), 'created-1');
      expect(platform.createRequests, hasLength(1));
    });
  });

  test(
    'native cleanup waits for inventory removal, not just the close reply',
    () async {
      const channel = MethodChannel('mixin.one/desktop_multi_window');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var closed = false;
      var inventoryReads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'window_close') return null;
        if (call.method == 'getAllWindows') {
          inventoryReads++;
          if (inventoryReads < 3) {
            return [
              {'windowId': 'native-1', 'windowArgument': ''},
            ];
          }
          closed = true;
          return [];
        }
        throw StateError('unexpected native method ${call.method}');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await const DesktopMultiWindowPlatform().closeWindow(
        MultiWindowController(
          windowId: 'native-1',
          arguments: '',
          nativeController: WindowController.fromWindowId('native-1'),
        ),
      );
      expect(closed, isTrue);
      expect(inventoryReads, 3);
    },
  );

  test(
    'a close race is successful only when native inventory confirms absence',
    () async {
      const channel = MethodChannel('mixin.one/desktop_multi_window');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'window_close') {
          throw PlatformException(code: 'WINDOW_CLOSED');
        }
        return [];
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await const DesktopMultiWindowPlatform().closeWindow(
        MultiWindowController(
          windowId: 'gone',
          arguments: '',
          nativeController: WindowController.fromWindowId('gone'),
        ),
      );
    },
  );

  test('mac window protocol carries category and lifecycle state', () {
    const handle = MacWindowHandle(
      id: 'window-1',
      category: ModuleCategory.basic,
    );
    const event = MacWindowEvent(
      handle: handle,
      lifecycle: MacWindowLifecycle.firstFrameReady,
      elapsed: Duration(milliseconds: 12),
    );

    expect(event.handle.category, ModuleCategory.basic);
    expect(event.lifecycle, MacWindowLifecycle.firstFrameReady);
    expect(event.elapsed.inMilliseconds, 12);
  });

  test('reuses a live category window', () async {
    final diagnostics = <Map<String, Object>>[];
    final platform = _FakeMultiWindowPlatform()
      ..windows.add(_categoryWindow('live', ModuleCategory.basic));
    final manager = MultiWindowManager.forTesting(
      platform,
      diagnosticSink: diagnostics.add,
    );

    final windowId = await manager.createCategoryWindow(ModuleCategory.basic);

    expect(windowId, 'live');
    expect(platform.shownWindowIds, ['live']);
    expect(platform.createdWindowIds, isEmpty);
    final reused = diagnostics.singleWhere(
      (event) => event['operation'] == 'reuse_window',
    );
    expect(reused, containsPair('operation', 'reuse_window'));
    expect(reused, containsPair('category', 'basic'));
    expect(reused, containsPair('argumentsType', 'String'));
    expect(reused, containsPair('controllerId', 'live'));
    expect(reused['elapsedMs'], isA<int>());
  });

  test('concurrent requests for one category create one window', () async {
    final creationStarted = Completer<void>();
    final allowCreation = Completer<void>();
    final platform = _FakeMultiWindowPlatform()
      ..beforeCreateWindow = (_) async {
        if (!creationStarted.isCompleted) creationStarted.complete();
        await allowCreation.future;
      };
    final manager = MultiWindowManager.forTesting(platform);

    final first = manager.createCategoryWindow(ModuleCategory.basic);
    final second = manager.createCategoryWindow(ModuleCategory.basic);
    await creationStarted.future;
    allowCreation.complete();

    expect(await Future.wait([first, second]), ['created-1', 'created-1']);
    expect(platform.createRequests, hasLength(1));
    expect(platform.createdWindowIds, ['created-1']);
  });

  test(
    'hidden startup waits for readiness before showing or publishing',
    () async {
      final ready = Completer<void>();
      final waiting = Completer<void>();
      final platform = _FakeMultiWindowPlatform()
        ..beforeReady = (_) {
          waiting.complete();
          return ready.future;
        };
      final manager = MultiWindowManager.forTesting(platform);
      final opened = manager.createCategoryWindow(ModuleCategory.basic);
      await waiting.future;
      expect(platform.createRequests.single.hiddenAtLaunch, isTrue);
      expect(platform.shownWindowIds, isEmpty);
      expect(manager.isCategoryOpen(ModuleCategory.basic), isFalse);
      ready.complete();
      expect(await opened, 'created-1');
      expect(platform.shownWindowIds, ['created-1']);
      expect(manager.isCategoryOpen(ModuleCategory.basic), isTrue);
    },
  );

  test(
    'failed readiness closes the hidden window and permits a new attempt',
    () async {
      final platform = _FakeMultiWindowPlatform()
        ..beforeReady = (_) async {
          throw StateError('bootstrap failed');
        };
      final manager = MultiWindowManager.forTesting(platform);
      await expectLater(
        manager.createCategoryWindow(ModuleCategory.basic),
        throwsStateError,
      );
      expect(platform.closedWindowIds, ['created-1']);
      expect(platform.windows, isEmpty);
      expect(manager.isCategoryOpen(ModuleCategory.basic), isFalse);
      platform.beforeReady = null;
      expect(
        await manager.createCategoryWindow(ModuleCategory.basic),
        'created-2',
      );
      expect(platform.shownWindowIds, ['created-2']);
    },
  );

  test('startup timeout cleans up and ignores a late ready response', () async {
    final ready = Completer<void>();
    final platform = _FakeMultiWindowPlatform()
      ..beforeReady = (_) => ready.future;
    final manager = MultiWindowManager.forTesting(
      platform,
      startupTimeout: const Duration(milliseconds: 10),
    );
    await expectLater(
      manager.createCategoryWindow(ModuleCategory.basic),
      throwsA(isA<TimeoutException>()),
    );
    ready.complete();
    await Future<void>.delayed(Duration.zero);
    expect(platform.closedWindowIds, ['created-1']);
    expect(platform.shownWindowIds, isEmpty);
    expect(manager.isCategoryOpen(ModuleCategory.basic), isFalse);
  });

  test('a native window returned after creation timeout is closed', () async {
    final create = Completer<void>();
    final platform = _FakeMultiWindowPlatform()
      ..beforeCreateWindow = (_) => create.future;
    final manager = MultiWindowManager.forTesting(
      platform,
      startupTimeout: const Duration(milliseconds: 10),
    );
    await expectLater(
      manager.createCategoryWindow(ModuleCategory.basic),
      throwsA(isA<TimeoutException>()),
    );
    create.complete();
    await Future<void>.delayed(Duration.zero);
    expect(platform.closedWindowIds, ['created-1']);
    expect(platform.windows, isEmpty);
    expect(platform.shownWindowIds, isEmpty);
  });

  test(
    'failed cleanup must succeed before another native window is created',
    () async {
      final platform = _FakeMultiWindowPlatform()
        ..beforeReady = (_) async {
          throw StateError('bootstrap failed');
        }
        ..failClose = true;
      final manager = MultiWindowManager.forTesting(platform);
      await expectLater(
        manager.createCategoryWindow(ModuleCategory.basic),
        throwsStateError,
      );
      await expectLater(
        manager.createCategoryWindow(ModuleCategory.basic),
        throwsStateError,
      );
      expect(platform.createRequests, hasLength(1));
      platform.failClose = false;
      platform.beforeReady = null;
      expect(
        await manager.createCategoryWindow(ModuleCategory.basic),
        'created-2',
      );
      expect(platform.windows.map((window) => window.windowId), ['created-2']);
    },
  );

  test('failed shared creation is cleared so the category can retry', () async {
    final creationStarted = Completer<void>();
    final allowFailure = Completer<void>();
    final platform = _FakeMultiWindowPlatform()
      ..failedCreateAttempts.add(1)
      ..beforeCreateWindow = (_) async {
        if (!creationStarted.isCompleted) creationStarted.complete();
        await allowFailure.future;
      };
    final manager = MultiWindowManager.forTesting(platform);

    final first = manager.createCategoryWindow(ModuleCategory.ui);
    final second = manager.createCategoryWindow(ModuleCategory.ui);
    final failures = Future.wait([
      expectLater(first, throwsStateError),
      expectLater(second, throwsStateError),
    ]);
    await creationStarted.future;
    allowFailure.complete();
    await failures;

    expect(platform.createRequests, hasLength(1));
    expect(manager.isCategoryOpen(ModuleCategory.ui), isFalse);
    expect(await manager.createCategoryWindow(ModuleCategory.ui), 'created-1');
    expect(platform.createRequests, hasLength(2));
    expect(platform.createdWindowIds, ['created-1']);
    expect(manager.isCategoryOpen(ModuleCategory.ui), isTrue);
  });

  test(
    'an older calibration cannot erase a concurrently created category',
    () async {
      final oldSnapshotRequested = Completer<void>();
      final oldSnapshot = Completer<List<MultiWindowController>>();
      var reads = 0;
      final platform = _FakeMultiWindowPlatform();
      platform.readWindows = () {
        reads++;
        if (reads == 1) {
          oldSnapshotRequested.complete();
          return oldSnapshot.future;
        }
        return Future.value([...platform.windows]);
      };
      final manager = MultiWindowManager.forTesting(platform);

      final first = manager.createCategoryWindow(ModuleCategory.basic);
      await oldSnapshotRequested.future;
      // Another category must finish while the first category is still waiting.
      expect(
        await manager.createCategoryWindow(ModuleCategory.state),
        'created-1',
      );
      expect(manager.isCategoryOpen(ModuleCategory.state), isTrue);

      oldSnapshot.complete([]);
      expect(await first, 'created-2');
      expect(manager.isCategoryOpen(ModuleCategory.basic), isTrue);
      expect(manager.isCategoryOpen(ModuleCategory.state), isTrue);
      expect(platform.createdWindowIds, ['created-1', 'created-2']);
    },
  );

  test(
    'an unchanged newer calibration still rejects an older snapshot',
    () async {
      final platform = _FakeMultiWindowPlatform()
        ..windows.add(_categoryWindow('state-window', ModuleCategory.state));
      final manager = MultiWindowManager.forTesting(platform);
      expect(
        await manager.createCategoryWindow(ModuleCategory.state),
        'state-window',
      );

      final oldSnapshotRequested = Completer<void>();
      final oldSnapshot = Completer<List<MultiWindowController>>();
      final uiCreationStarted = Completer<void>();
      final allowUiCreation = Completer<void>();
      var reads = 0;
      platform.readWindows = () {
        reads++;
        if (reads == 1) {
          oldSnapshotRequested.complete();
          return oldSnapshot.future;
        }
        return Future.value([...platform.windows]);
      };
      platform.beforeCreateWindow = (configuration) async {
        final arguments = MultiWindowManager.parseArguments(
          configuration.arguments,
        );
        if (arguments.category == ModuleCategory.ui) {
          uiCreationStarted.complete();
          await allowUiCreation.future;
        }
      };

      final basic = manager.createCategoryWindow(ModuleCategory.basic);
      await oldSnapshotRequested.future;
      final ui = manager.createCategoryWindow(ModuleCategory.ui);
      await uiCreationStarted.future;
      oldSnapshot.complete([]);
      expect(await basic, 'created-1');
      allowUiCreation.complete();
      expect(await ui, 'created-2');

      expect(manager.isCategoryOpen(ModuleCategory.state), isTrue);
      expect(manager.isCategoryOpen(ModuleCategory.basic), isTrue);
      expect(manager.isCategoryOpen(ModuleCategory.ui), isTrue);
      expect(platform.createdWindowIds, ['created-1', 'created-2']);
    },
  );

  test('does not reuse a controller that closes before show', () async {
    final diagnostics = <Map<String, Object>>[];
    final platform = _FakeMultiWindowPlatform()
      ..windows.add(_categoryWindow('stale', ModuleCategory.state))
      ..failShowWindowIds.add('stale');
    final manager = MultiWindowManager.forTesting(
      platform,
      diagnosticSink: diagnostics.add,
    );

    final windowId = await manager.createCategoryWindow(ModuleCategory.state);

    expect(windowId, 'created-1');
    expect(platform.createdWindowIds, ['created-1']);
    expect(manager.isCategoryOpen(ModuleCategory.state), isTrue);
    expect(diagnostics.map((fields) => fields['operation']), [
      'window_open',
      'show_window_failed',
      'create_window',
      'window_open',
    ]);
    expect(diagnostics[1], contains('error'));
    expect(diagnostics[1], contains('stackTrace'));
    expect(diagnostics.last['phase'], 'succeeded');
  });

  test(
    'calibration removes a closed category entry before reopening',
    () async {
      final platform = _FakeMultiWindowPlatform()
        ..windows.add(_categoryWindow('first', ModuleCategory.platform));
      final manager = MultiWindowManager.forTesting(platform);

      expect(
        await manager.createCategoryWindow(ModuleCategory.platform),
        'first',
      );
      platform.windows.clear();

      expect(
        await manager.createCategoryWindow(ModuleCategory.platform),
        'created-1',
      );
      expect(platform.createdWindowIds, ['created-1']);
    },
  );

  test('category window arguments carry the active theme selection', () async {
    final platform = _FakeMultiWindowPlatform();
    final manager = MultiWindowManager.forTesting(platform)
      ..setThemeSelectionPayload(
        '{"version":1,"mode":"dark","palette":"graphiteForge"}',
      );

    await manager.createCategoryWindow(ModuleCategory.ui);
    expect(platform.createRequests.single.enableFlutterGpu, isTrue);

    final arguments = MultiWindowManager.parseArguments(
      platform.windows.single.arguments,
    );
    expect(
      arguments.themeSelectionPayload,
      '{"version":1,"mode":"dark","palette":"graphiteForge"}',
    );
  });

  test(
    'locale snapshots reach categories and new windows inherit current preference',
    () async {
      final platform = _FakeMultiWindowPlatform()
        ..windows.add(_categoryWindow('existing', ModuleCategory.basic))
        ..windows.add(
          const MultiWindowController(
            windowId: 'main',
            arguments: '{"type":"main"}',
            nativeController: null,
          ),
        );
      final manager = MultiWindowManager.forTesting(platform)
        ..configureLocale('main', 'system');
      await manager.updateLocalePreference('en');
      await manager.updateLocalePreference('zh');
      expect(platform.invocations.map((value) => value.$1), [
        'existing',
        'existing',
      ]);
      expect(platform.invocations.last.$3, {'preference': 'zh', 'revision': 2});
      await manager.createCategoryWindow(ModuleCategory.ui);
      final arguments = MultiWindowManager.parseArguments(
        platform.createRequests.single.arguments,
      );
      expect(arguments.mainWindowId, 'main');
      expect(arguments.localePreference, 'zh');
      expect(arguments.localeRevision, 2);
    },
  );

  test('close wins while a reuse acknowledgement is pending', () async {
    final p = _FakeMultiWindowPlatform();
    final m = MultiWindowManager.forTesting(p);
    final id = (await m.createModuleWindow('/x'))!;
    final started = Completer<void>();
    final shown = Completer<void>();
    p.beforeShow = (_) {
      started.complete();
      return shown.future;
    };
    final reuse = m.createModuleWindow('/x');
    await started.future;
    await m.manageModuleWindow(id, close: true);
    shown.complete();
    await expectLater(reuse, throwsStateError);
    expect(p.createdWindowIds, [id]);
    expect(await m.moduleWindows(), isEmpty);
  });

  test(
    'concurrent close requests share cleanup and reopen with a fresh ID',
    () async {
      final p = _FakeMultiWindowPlatform();
      final m = MultiWindowManager.forTesting(p);
      final id = (await m.createModuleWindow('/x'))!;
      final started = Completer<void>();
      final done = Completer<void>();
      p.beforeClose = () {
        started.complete();
        return done.future;
      };
      final first = m.manageModuleWindow(id, close: true);
      final second = m.manageModuleWindow(id, close: true);
      await started.future;
      final next = m.createModuleWindow('/x');
      expect(await m.moduleWindows(), isEmpty);
      done.complete();
      await Future.wait([first, second]);
      expect(await next, 'created-2');
      expect(p.closedWindowIds, [id]);
      expect(p.shownWindowIds, [id, 'created-2']);
    },
  );

  test(
    'timed out close prevents stale reuse until inventory confirms exit',
    () async {
      final p = _FakeMultiWindowPlatform();
      final m = MultiWindowManager.forTesting(
        p,
        startupTimeout: const Duration(milliseconds: 30),
      );
      final id = (await m.createModuleWindow('/x'))!;
      final done = Completer<void>();
      p.beforeClose = () => done.future;
      await expectLater(
        m.manageModuleWindow(id, close: true),
        throwsA(isA<TimeoutException>()),
      );
      await expectLater(m.createModuleWindow('/x'), throwsStateError);
      expect(p.shownWindowIds, [id]);
      done.complete();
      await Future<void>.delayed(Duration.zero);
      expect(await m.createModuleWindow('/x'), 'created-2');
    },
  );

  test(
    'theme fanout isolates a silent peer and ignores stale inventories',
    () async {
      final p = _FakeMultiWindowPlatform()
        ..windows.addAll([
          _categoryWindow('silent', ModuleCategory.basic),
          _categoryWindow('live', ModuleCategory.ui),
        ]);
      final m = MultiWindowManager.forTesting(
        p,
        startupTimeout: const Duration(milliseconds: 40),
      );
      final silent = Completer<void>();
      p.beforeInvoke = (c) async {
        if (c.windowId == 'silent') await silent.future;
      };
      final old = Completer<List<MultiWindowController>>();
      p.readWindows = () => old.future;
      final stale = m.updateThemeSelection('old');
      p.readWindows = null;
      final latest = m.updateThemeSelection('new');
      old.complete(p.windows);
      await stale;
      await Future<void>.delayed(Duration.zero);
      expect(p.invocations.map((v) => v.$3), ['new', 'new']);
      await latest;
      silent.complete();
    },
  );

  test('theme changes are sent only to category windows', () async {
    final platform = _FakeMultiWindowPlatform()
      ..windows.add(_categoryWindow('category', ModuleCategory.basic))
      ..windows.add(
        const MultiWindowController(
          windowId: 'main',
          arguments: '{"type":"main"}',
          nativeController: null,
        ),
      );
    final manager = MultiWindowManager.forTesting(platform);

    await manager.updateThemeSelection('dark');

    expect(platform.invocations, [
      ('category', MultiWindowManager.themeSelectionMethod, 'dark'),
    ]);
  });

  for (final stalled in [false, true]) {
    test(
      'locale broadcast continues after a ${stalled ? 'silent' : 'closed'} child',
      () async {
        final delivery = Completer<void>();
        final platform = _FakeMultiWindowPlatform()
          ..windows.addAll([
            _categoryWindow('unavailable', ModuleCategory.basic),
            _categoryWindow('healthy', ModuleCategory.ui),
          ])
          ..beforeInvoke = (controller) async {
            if (controller.windowId != 'unavailable') return;
            if (stalled) {
              await delivery.future;
            } else {
              throw StateError('child closed during broadcast');
            }
          };
        final manager = MultiWindowManager.forTesting(
          platform,
          startupTimeout: const Duration(milliseconds: 20),
        )..configureLocale('main', 'system');

        await manager.updateLocalePreference('en');
        expect(platform.invocations.map((call) => call.$1), [
          'unavailable',
          'healthy',
        ]);
        expect(platform.invocations.last.$3, {
          'preference': 'en',
          'revision': 1,
        });
        delivery.complete();
        await manager.updateLocalePreference('zh');
        expect(platform.invocations.last.$3, {
          'preference': 'zh',
          'revision': 2,
        });
      },
    );
  }

  for (final stalled in [false, true]) {
    test(
      'locale preference survives ${stalled ? 'silent' : 'failed'} inventory',
      () async {
        final inventory = Completer<List<MultiWindowController>>();
        final platform = _FakeMultiWindowPlatform()
          ..readWindows = () async {
            if (stalled) return inventory.future;
            throw StateError('inventory unavailable');
          };
        final manager = MultiWindowManager.forTesting(
          platform,
          startupTimeout: const Duration(milliseconds: 20),
        );
        await manager.updateLocalePreference('en');
        expect(manager.localeSnapshot, {'preference': 'en', 'revision': 1});
        expect(platform.invocations, isEmpty);
        inventory.complete([]);
        platform.readWindows = null;
        await manager.createCategoryWindow(ModuleCategory.basic);
        final arguments = MultiWindowManager.parseArguments(
          platform.createRequests.single.arguments,
        );
        expect(arguments.localePreference, 'en');
        expect(arguments.localeRevision, 1);
      },
    );
  }

  test(
    'reuse timeout releases pending request without closing a live window',
    () async {
      final firstShow = Completer<void>();
      final secondShow = Completer<void>();
      final diagnostics = <Map<String, Object>>[];
      final platform = _FakeMultiWindowPlatform()
        ..windows.add(_categoryWindow('live', ModuleCategory.basic))
        ..beforeShow = (_) => firstShow.future;
      final manager = MultiWindowManager.forTesting(
        platform,
        startupTimeout: const Duration(milliseconds: 20),
        diagnosticSink: diagnostics.add,
      );
      await expectLater(
        manager.createCategoryWindow(ModuleCategory.basic),
        throwsA(isA<TimeoutException>()),
      );
      expect(platform.closedWindowIds, isEmpty);
      expect(
        diagnostics.where(
          (event) => event['operation'] == 'show_window_failed',
        ),
        hasLength(1),
      );
      expect(diagnostics.last['phase'], 'timed_out');
      platform.beforeShow = (_) => secondShow.future;
      final retry = manager.createCategoryWindow(ModuleCategory.basic);
      firstShow.complete();
      await Future<void>.delayed(Duration.zero);
      final concurrent = manager.createCategoryWindow(ModuleCategory.basic);
      expect(identical(retry, concurrent), isTrue);
      secondShow.complete();
      expect(await retry, 'live');
      expect(await concurrent, 'live');
      expect(platform.shownWindowIds, ['live', 'live']);
      expect(platform.createdWindowIds, isEmpty);
      expect(platform.closedWindowIds, isEmpty);
    },
  );

  test('reuse failure also bounds its recovery inventory read', () async {
    final inventory = Completer<List<MultiWindowController>>();
    final platform = _FakeMultiWindowPlatform()
      ..windows.add(_categoryWindow('live', ModuleCategory.basic));
    platform.beforeShow = (_) async {
      platform.readWindows = () => inventory.future;
      throw StateError('show unavailable');
    };
    final manager = MultiWindowManager.forTesting(
      platform,
      startupTimeout: const Duration(milliseconds: 20),
    );
    await expectLater(
      manager.createCategoryWindow(ModuleCategory.basic),
      throwsA(isA<TimeoutException>()),
    );
    inventory.complete(platform.windows);
    platform.readWindows = null;
    platform.beforeShow = null;
    expect(await manager.createCategoryWindow(ModuleCategory.basic), 'live');
    expect(platform.createdWindowIds, isEmpty);
  });
}

MultiWindowController _categoryWindow(
  String windowId,
  ModuleCategory category,
) => MultiWindowController(
  windowId: windowId,
  arguments: '{"type":"category","category":"${category.name}"}',
  nativeController: null,
);

class _FakeMultiWindowPlatform implements MultiWindowPlatform {
  final List<MultiWindowController> windows = [];
  Future<void> Function()? beforeClose;
  final Set<String> failShowWindowIds = {};
  final List<String> shownWindowIds = [];
  final List<String> createdWindowIds = [];
  final List<String> closedWindowIds = [];
  Future<void> Function(MultiWindowController)? beforeReady;
  Future<void> Function(MultiWindowController)? beforeShow;
  Future<void> Function(MultiWindowController)? beforeInvoke;
  bool failClose = false;
  final List<(String, String, Object?)> invocations = [];
  final List<WindowConfiguration> createRequests = [];
  final Set<int> failedCreateAttempts = {};
  Future<void> Function(WindowConfiguration)? beforeCreateWindow;
  Future<List<MultiWindowController>> Function()? readWindows;

  @override
  Future<List<MultiWindowController>> getAllWindows() async =>
      readWindows == null ? [...windows] : await readWindows!();

  @override
  Future<MultiWindowController> createWindow(
    WindowConfiguration configuration,
  ) async {
    createRequests.add(configuration);
    final attempt = createRequests.length;
    await beforeCreateWindow?.call(configuration);
    if (failedCreateAttempts.contains(attempt)) {
      throw StateError('window creation failed');
    }
    final controller = MultiWindowController(
      windowId: 'created-${createdWindowIds.length + 1}',
      arguments: configuration.arguments,
      nativeController: null,
    );
    createdWindowIds.add(controller.windowId);
    windows.add(controller);
    return controller;
  }

  @override
  Future<void> showWindow(MultiWindowController controller) async {
    shownWindowIds.add(controller.windowId);
    await beforeShow?.call(controller);
    if (failShowWindowIds.contains(controller.windowId)) {
      windows.removeWhere((window) => window.windowId == controller.windowId);
      throw StateError('window closed before show');
    }
  }

  @override
  Future<void> waitUntilReady(MultiWindowController controller) async {
    await beforeReady?.call(controller);
  }

  @override
  Future<void> closeWindow(MultiWindowController controller) async {
    if (failClose) throw StateError('native close failed');
    closedWindowIds.add(controller.windowId);
    await beforeClose?.call();
    windows.removeWhere((window) => window.windowId == controller.windowId);
  }

  @override
  Future<void> invokeMethod(
    MultiWindowController controller,
    String method,
    Object? arguments,
  ) async {
    invocations.add((controller.windowId, method, arguments));
    await beforeInvoke?.call(controller);
  }
}
