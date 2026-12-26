import 'dart:async';
import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';

import '../../module_registry/module_category.dart';
import 'platform_support_io.dart'
    if (dart.library.js_interop) 'platform_support_web.dart';

class FocusWindowLimitReached implements Exception {
  const FocusWindowLimitReached();
}

class MultiWindowManager {
  static const maxFocusWindows = 5;

  // Inventory includes hidden and closing children. Reserve a slot before
  // starting native creation, even if its caller later times out.
  final _childKeys = <String, String>{};
  final _creatingKeys = <String>{};

  MultiWindowManager._({MultiWindowPlatform? platform})
    : _enabled = isSupported,
      _platform = platform ?? const DesktopMultiWindowPlatform(),
      _startupTimeout = const Duration(seconds: 15),
      _diagnosticSink = _printDiagnostic;

  @visibleForTesting
  MultiWindowManager.forTesting(
    MultiWindowPlatform platform, {
    MultiWindowDiagnosticSink? diagnosticSink,
    Duration startupTimeout = const Duration(seconds: 15),
    bool enabled = true,
  }) : _enabled = enabled,
       _platform = platform,
       _startupTimeout = startupTimeout,
       _diagnosticSink = diagnosticSink ?? _printDiagnostic;

  static final MultiWindowManager instance = MultiWindowManager._();

  static bool get isSupported => multiWindowPlatformSupported;

  final Map<String, String> _readyWindows = {};
  final Map<String, Future<String?>> _pendingWindows = {};
  final _closing = <String, Future<void>>{};
  final _uncertainClose = <String>{};
  final Set<String> _unreadyWindowIds = {};
  final Map<String, MultiWindowController> _failedStartupWindows = {};
  int _windowStateVersion = 0;
  final bool _enabled;
  final MultiWindowPlatform _platform;
  final Duration _startupTimeout;
  final MultiWindowDiagnosticSink _diagnosticSink;
  late final String _diagnosticSessionId =
      'manager-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';
  int _nextOpenOperation = 0;
  // The singleton observes windows for the process lifetime.
  // ignore: cancel_subscriptions
  StreamSubscription<void>? _windowCloseListener;
  String _themeSelectionPayload = 'system';

  static const themeSelectionMethod = 'themeSelectionChanged';
  static const openRouteMethod = 'openRouteInMain';
  static const readyMethod = 'windowReady';
  static const localeRequestMethod = 'localePreferenceRequest';
  static const localeSnapshotMethod = 'localeSnapshot';
  String? _mainWindowId;
  String _localePreference = 'system';
  int _localeRevision = 0;
  Map<String, Object> get localeSnapshot => {
    'preference': _localePreference,
    'revision': _localeRevision,
  };

  void configureLocale(String mainWindowId, String preference) {
    _mainWindowId = mainWindowId;
    _localePreference = preference;
  }

  Future<void> updateLocalePreference(String preference) async {
    _localePreference = preference;
    _localeRevision++;
    if (!_enabled) return;
    final revision = _localeRevision;
    await _broadcast(
      localeSnapshotMethod,
      localeSnapshot,
      () => revision == _localeRevision,
    );
  }

  Future<void> _broadcast(
    String method,
    Object payload,
    bool Function() current,
  ) async {
    final List<MultiWindowController> controllers;
    try {
      controllers = await _platform.getAllWindows().timeout(_startupTimeout);
    } catch (error) {
      debugPrint('[multi-window] $method inventory failed: $error');
      return;
    }
    if (!current()) return;
    await Future.wait(
      controllers.map((controller) async {
        final id = controller.windowId;
        if (_closing.containsKey(id) ||
            _uncertainClose.contains(id) ||
            parseArguments(controller.arguments).type == WindowType.main) {
          return;
        }
        try {
          await _platform
              .invokeMethod(controller, method, payload)
              .timeout(_startupTimeout);
        } catch (error) {
          debugPrint('[multi-window] $method skipped for $id: $error');
        }
      }),
    );
  }

  /// Starts window lifecycle observation and removes stale entries.
  Future<void> initialize() async {
    if (!_enabled) return;
    _windowCloseListener ??= onWindowsChanged.listen((_) {
      unawaited(
        _calibrateWindows().catchError((Object error) {
          debugPrint('[multi-window] inventory refresh failed: $error');
        }),
      );
    });
    await _calibrateWindows();
  }

  Future<String?> createCategoryWindow(ModuleCategory category) {
    return _openWindow(
      WindowArguments(type: WindowType.category, category: category),
    );
  }

  Future<String?> createModuleWindow(String path, {String? initialLocation}) =>
      _openWindow(
        WindowArguments(
          type: WindowType.module,
          modulePath: path,
          initialLocation: initialLocation,
        ),
      );

  Future<List<MultiWindowController>> moduleWindows() async {
    if (!_enabled) return const [];
    await _calibrateWindows();
    return (await _platform.getAllWindows().timeout(_startupTimeout)).where((
      controller,
    ) {
      final args = parseArguments(controller.arguments);
      final key = args.reuseKey;
      return args.type == WindowType.module &&
          !_closing.containsKey(controller.windowId) &&
          !_pendingWindows.containsKey(key) &&
          _readyWindows[key] == controller.windowId;
    }).toList();
  }

  Future<void> manageModuleWindow(String id, {required bool close}) async {
    if (!_enabled) return;
    if (close) {
      return _closing.putIfAbsent(
        id,
        () => _manage(id, close: true).whenComplete(() {
          unawaited(_closing.remove(id));
        }),
      );
    }
    await _manage(id, close: false);
  }

  Future<void> _manage(String id, {required bool close}) async {
    await _calibrateWindows();
    final inventory = await _platform.getAllWindows().timeout(_startupTimeout);
    for (final c in inventory) {
      if (c.windowId != id) continue;
      final args = parseArguments(c.arguments);
      final key = args.reuseKey;
      if (args.type != WindowType.module ||
          key == null ||
          _readyWindows[key] != id) {
        return;
      }
      if (!close) {
        if (_closing.containsKey(id) ||
            _uncertainClose.contains(id) ||
            _pendingWindows.containsKey(key)) {
          return;
        }
        await _platform.showWindow(c).timeout(_startupTimeout);
        return;
      }
      try {
        await _platform.closeWindow(c).timeout(_startupTimeout);
      } on TimeoutException {
        // A timed-out native close may still complete. Do not reuse this ID.
        _uncertainClose.add(id);
        rethrow;
      }
      _uncertainClose.remove(id);
      if (_readyWindows[key] == id) _removeReadyWindow(key);
      return;
    }
  }

  Future<String?> _openWindow(WindowArguments definition) {
    if (!_enabled) return Future.value(null);
    final key = definition.reuseKey!;
    return _pendingWindows.putIfAbsent(key, () async {
      final operationId = 'open-${++_nextOpenOperation}';
      final stopwatch = Stopwatch()..start();
      void record(String phase, {String? controllerId, Object? error}) {
        _emitDiagnostic({
          'operation': 'window_open',
          'phase': phase,
          'sessionId': _diagnosticSessionId,
          'operationId': operationId,
          if (definition.modulePath case final path?) 'modulePath': path,
          if (definition.category case final category?)
            'category': category.name,
          if (controllerId != null) 'controllerId': controllerId,
          'elapsedMs': stopwatch.elapsedMilliseconds,
          if (error != null) 'errorType': error.runtimeType.toString(),
        });
      }

      record('started');
      try {
        final id = await _createWindow(key, definition);
        record('succeeded', controllerId: id);
        return id;
      } catch (error) {
        record(
          error is TimeoutException ? 'timed_out' : 'failed',
          error: error,
        );
        rethrow;
      } finally {
        // Concurrent callers share one attempt and one diagnostic lifecycle.
        unawaited(_pendingWindows.remove(key));
      }
    });
  }

  Future<String> _createWindow(String key, WindowArguments definition) async {
    final stopwatch = Stopwatch()..start();
    final failed = _failedStartupWindows[key];
    if (failed != null) {
      await _platform.closeWindow(failed).timeout(const Duration(seconds: 3));
      _failedStartupWindows.remove(key);
    }
    await _calibrateWindows();

    final closing = _closing[_readyWindows[key]];
    if (closing != null) {
      await closing;
      await _calibrateWindows();
    }
    if (_uncertainClose.contains(_readyWindows[key])) {
      throw StateError('Window close has not been confirmed');
    }

    if (_readyWindows.containsKey(key)) {
      final existingId = _readyWindows[key]!;
      final controllers = await _platform.getAllWindows().timeout(
        _startupTimeout,
      );
      for (final c in controllers) {
        if (c.windowId == existingId) {
          if (_closing.containsKey(existingId) ||
              _uncertainClose.contains(existingId)) {
            throw StateError('Window is closing');
          }
          try {
            await _platform.showWindow(c).timeout(_startupTimeout);
          } catch (error, stackTrace) {
            _recordDiagnostic(
              key: key,
              arguments: c.arguments,
              controllerId: existingId,
              operation: 'show_window_failed',
              stopwatch: stopwatch,
              error: error,
              stackTrace: stackTrace,
            );
            if (_closing.containsKey(existingId) ||
                _uncertainClose.contains(existingId) ||
                _readyWindows[key] != existingId) {
              rethrow;
            }
            final liveWindowIds = (await _platform.getAllWindows().timeout(
              _startupTimeout,
            )).map((controller) => controller.windowId).toSet();
            if (liveWindowIds.contains(existingId)) rethrow;
            _removeReadyWindow(key);
            break;
          }
          // A user close takes precedence over an in-flight focus request.
          if (_closing.containsKey(existingId) ||
              _uncertainClose.contains(existingId) ||
              _readyWindows[key] != existingId) {
            throw StateError('Window closed during reuse');
          }
          _recordDiagnostic(
            key: key,
            arguments: c.arguments,
            controllerId: existingId,
            operation: 'reuse_window',
            stopwatch: stopwatch,
          );
          return existingId;
        }
      }
      _removeReadyWindow(key);
    }

    final args = jsonEncode({
      'type': definition.type.name,
      if (definition.category case final category?) 'category': category.name,
      if (definition.modulePath case final path?) 'modulePath': path,
      if (definition.initialLocation case final location?)
        'initialLocation': location,
      'themeSelection': _themeSelectionPayload,
      'mainWindowId': _mainWindowId,
      'localePreference': _localePreference,
      'localeRevision': _localeRevision,
    });

    final config = WindowConfiguration(
      hiddenAtLaunch: true,
      arguments: args,
      enableFlutterGpu: true,
    );

    // Future.timeout cannot cancel native creation. A late result must be
    // closed, rather than becoming an orphaned hidden engine.
    var abandoned = false;
    final reserved = _creatingKeys
        .where((k) => !_childKeys.containsValue(k))
        .length;
    if (_creatingKeys.contains(key)) {
      throw StateError('Native window creation still pending');
    }
    if (_childKeys.length + reserved >= maxFocusWindows) {
      throw const FocusWindowLimitReached();
    }
    _creatingKeys.add(key);
    Future<MultiWindowController> createReserved() async {
      try {
        final controller = await _platform.createWindow(config);
        if (controller.windowId.isNotEmpty) {
          _childKeys[controller.windowId] = key;
          _unreadyWindowIds.add(controller.windowId);
          _windowStateVersion++;
        }
        if (abandoned && !await _closeFailedWindow(controller)) {
          _failedStartupWindows[key] = controller;
        }
        return controller;
      } finally {
        _creatingKeys.remove(key);
      }
    }

    final creation = createReserved();
    late final MultiWindowController controller;
    try {
      controller = await creation.timeout(_startupTimeout);
    } catch (_) {
      abandoned = true;
      rethrow;
    }
    if (controller.windowId.isEmpty) {
      throw StateError('Native window creation returned an empty identity');
    }

    // An inventory update can confirm native teardown while either
    // acknowledgement is in flight. It wins over the late acknowledgement.
    void requireStartingWindow() {
      if (!_unreadyWindowIds.contains(controller.windowId)) {
        throw StateError('Window closed during startup');
      }
    }

    try {
      await _platform.waitUntilReady(controller).timeout(_startupTimeout);
      requireStartingWindow();
      await _platform.showWindow(controller).timeout(_startupTimeout);
      requireStartingWindow();
    } catch (error, stackTrace) {
      _removeReadyWindow(key);
      if (_unreadyWindowIds.contains(controller.windowId) &&
          !await _closeFailedWindow(controller)) {
        _failedStartupWindows[key] = controller;
      }
      _recordDiagnostic(
        key: key,
        arguments: controller.arguments,
        controllerId: controller.windowId,
        operation: 'startup_failed',
        stopwatch: stopwatch,
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }

    _unreadyWindowIds.remove(controller.windowId);
    _readyWindows[key] = controller.windowId;
    _windowStateVersion++;
    _recordDiagnostic(
      key: key,
      arguments: controller.arguments,
      controllerId: controller.windowId,
      operation: 'create_window',
      stopwatch: stopwatch,
    );
    return controller.windowId;
  }

  Future<bool> _closeFailedWindow(MultiWindowController controller) async {
    try {
      await _platform
          .closeWindow(controller)
          .timeout(const Duration(seconds: 3));
      return true;
    } catch (error) {
      debugPrint(
        '[multi-window] startup cleanup failed for ${controller.windowId}: $error',
      );
      return false;
    }
  }

  Future<void> _calibrateWindows() async {
    final version = _windowStateVersion;
    final controllers = await _platform.getAllWindows().timeout(
      _startupTimeout,
    );
    // A list captured before a concurrent mutation cannot replace newer state.
    if (version != _windowStateVersion) return;
    final liveIds = controllers
        .map((controller) => controller.windowId)
        .toSet();
    _uncertainClose.retainWhere(liveIds.contains);
    _unreadyWindowIds.retainWhere(liveIds.contains);
    _childKeys.clear();
    final liveWindows = <String, String>{};
    for (final controller in controllers) {
      final arguments = parseArguments(controller.arguments);
      if (arguments.reuseKey case final key?) {
        _childKeys[controller.windowId] = key;
        if (_creatingKeys.contains(key)) continue;
        // Native inventory includes hidden windows still starting. They must
        // not be advertised as reusable until their startup barrier completes.
        if (_unreadyWindowIds.contains(controller.windowId)) continue;
        liveWindows[key] = controller.windowId;
      }
    }
    // Even an unchanged accepted snapshot supersedes older pending snapshots.
    _windowStateVersion++;
    if (mapEquals(_readyWindows, liveWindows)) return;
    _readyWindows
      ..clear()
      ..addAll(liveWindows);
  }

  void _removeReadyWindow(String key) {
    if (_readyWindows.remove(key) != null) _windowStateVersion++;
  }

  void _recordDiagnostic({
    required String key,
    required Object? arguments,
    required String controllerId,
    required String operation,
    required Stopwatch stopwatch,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _emitDiagnostic({
      if (key.startsWith('category:')) 'category': key.substring(9),
      if (key.startsWith('module:')) 'modulePath': key.substring(7),
      'argumentsType': arguments.runtimeType.toString(),
      'controllerId': controllerId,
      'operation': operation,
      'elapsedMs': stopwatch.elapsedMilliseconds,
      if (error != null) 'error': error.toString(),
      if (stackTrace != null) 'stackTrace': stackTrace.toString(),
    });
  }

  void _emitDiagnostic(Map<String, Object> fields) {
    try {
      _diagnosticSink(fields);
    } catch (_) {
      // A diagnostic consumer must not alter window creation or cleanup.
    }
  }

  bool isCategoryOpen(ModuleCategory category) =>
      _readyWindows.containsKey('category:${category.name}');

  void setThemeSelectionPayload(String payload) {
    _themeSelectionPayload = payload;
  }

  Future<void> updateThemeSelection(String payload) async {
    _themeSelectionPayload = payload;
    if (!_enabled) return;
    await _broadcast(
      themeSelectionMethod,
      payload,
      () => payload == _themeSelectionPayload,
    );
  }

  static WindowArguments parseArguments(dynamic args) {
    if (args is! String || args.isEmpty) {
      return const WindowArguments(type: WindowType.main);
    }
    try {
      final map = jsonDecode(args) as Map<String, dynamic>;
      return WindowArguments.fromJson(map);
    } catch (_) {
      return const WindowArguments(type: WindowType.main);
    }
  }
}

typedef MultiWindowDiagnosticSink = void Function(Map<String, Object> fields);

void _printDiagnostic(Map<String, Object> fields) {
  debugPrint('[multi-window] ${jsonEncode(fields)}');
}

abstract interface class MultiWindowPlatform {
  Future<List<MultiWindowController>> getAllWindows();

  Future<MultiWindowController> createWindow(WindowConfiguration configuration);

  Future<void> showWindow(MultiWindowController controller);

  Future<void> waitUntilReady(MultiWindowController controller);

  Future<void> closeWindow(MultiWindowController controller);

  Future<void> invokeMethod(
    MultiWindowController controller,
    String method,
    Object? arguments,
  );
}

class MultiWindowController {
  const MultiWindowController({
    required this.windowId,
    required this.arguments,
    required this.nativeController,
  });

  final String windowId;
  final String arguments;
  final WindowController? nativeController;
}

class DesktopMultiWindowPlatform implements MultiWindowPlatform {
  const DesktopMultiWindowPlatform();

  @override
  Future<List<MultiWindowController>> getAllWindows() async =>
      (await WindowController.getAll())
          .map(
            (controller) => MultiWindowController(
              windowId: controller.windowId,
              arguments: controller.arguments,
              nativeController: controller,
            ),
          )
          .toList();

  @override
  Future<MultiWindowController> createWindow(
    WindowConfiguration configuration,
  ) async {
    if (!MultiWindowManager.isSupported) {
      throw UnsupportedError('Native focus windows disabled on this host');
    }
    final controller = await WindowController.create(configuration);
    return MultiWindowController(
      windowId: controller.windowId,
      arguments: controller.arguments,
      nativeController: controller,
    );
  }

  @override
  Future<void> showWindow(MultiWindowController controller) =>
      controller.nativeController!.show();

  @override
  Future<void> closeWindow(MultiWindowController controller) async {
    final elapsed = Stopwatch()..start();
    const timeout = Duration(seconds: 3);
    Future<bool> exists() async {
      final remaining = timeout - elapsed.elapsed;
      if (remaining <= Duration.zero) {
        throw TimeoutException('Window cleanup did not complete');
      }
      return (await WindowController.getAll().timeout(
        remaining,
      )).any((window) => window.windowId == controller.windowId);
    }

    try {
      await controller.nativeController!.closeNative().timeout(timeout);
    } catch (_) {
      // The window may have closed between the inventory read and this call.
      if (!await exists()) return;
      rethrow;
    }
    while (await exists()) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  @override
  Future<void> waitUntilReady(MultiWindowController controller) async {
    final elapsed = Stopwatch()..start();
    const timeout = Duration(seconds: 15);
    while (true) {
      final remaining = timeout - elapsed.elapsed;
      if (remaining <= Duration.zero) {
        throw TimeoutException('Window did not become ready');
      }
      try {
        await controller.nativeController!
            .invokeMethod<void>(MultiWindowManager.readyMethod)
            .timeout(remaining);
        break;
      } on WindowChannelException catch (error) {
        if (error.code != 'NO_HANDLER' &&
            error.code != 'CHANNEL_UNREGISTERED' &&
            error.code != 'CHANNEL_NOT_FOUND') {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    if (waitsForNativeFirstFrame) {
      while (true) {
        final remaining = timeout - elapsed.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException('No native first frame');
        }
        if (await controller.nativeController!.isReadyToShow().timeout(
          remaining,
        )) {
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  @override
  Future<void> invokeMethod(
    MultiWindowController controller,
    String method,
    Object? arguments,
  ) => controller.nativeController!.invokeMethod<void>(method, arguments);
}

enum WindowType { main, category, module }

class WindowArguments {
  final WindowType type;
  final ModuleCategory? category;
  final String? modulePath;
  final String? initialLocation;

  String? get reuseKey => switch (type) {
    WindowType.category when category != null => 'category:${category!.name}',
    WindowType.module when modulePath != null => 'module:$modulePath',
    _ => null,
  };
  final String themeSelectionPayload;
  final String? mainWindowId;
  final String localePreference;
  final int localeRevision;

  const WindowArguments({
    required this.type,
    this.category,
    this.modulePath,
    this.initialLocation,
    this.themeSelectionPayload = 'system',
    this.mainWindowId,
    this.localePreference = 'system',
    this.localeRevision = 0,
  });

  factory WindowArguments.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String? ?? 'main';
    final type = switch (typeStr) {
      'category' => WindowType.category,
      'module' => WindowType.module,
      _ => WindowType.main,
    };
    ModuleCategory? category;
    if (type == WindowType.category && json['category'] != null) {
      category = ModuleCategory.values.firstWhere(
        (c) => c.name == json['category'],
        orElse: () => ModuleCategory.basic,
      );
    }
    return WindowArguments(
      type: type,
      category: category,
      modulePath: json['modulePath'] as String?,
      initialLocation: json['initialLocation'] as String?,
      mainWindowId: json['mainWindowId'] as String?,
      localePreference: json['localePreference'] as String? ?? 'system',
      localeRevision: json['localeRevision'] as int? ?? 0,
      themeSelectionPayload:
          json['themeSelection'] as String? ??
          json['themeMode'] as String? ??
          'system',
    );
  }
}
