import 'dart:async';
import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';

import '../../module_registry/module_category.dart';
import 'platform_support_io.dart'
    if (dart.library.js_interop) 'platform_support_web.dart';

class MultiWindowManager {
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
    final snapshot = localeSnapshot;
    final List<MultiWindowController> controllers;
    try {
      controllers = await _platform.getAllWindows().timeout(_startupTimeout);
    } catch (error) {
      debugPrint('[multi-window] locale sync inventory failed: $error');
      return;
    }
    for (final controller in controllers) {
      if (parseArguments(controller.arguments).type != WindowType.main) {
        try {
          await _platform
              .invokeMethod(controller, localeSnapshotMethod, snapshot)
              .timeout(_startupTimeout);
        } catch (error) {
          debugPrint(
            '[multi-window] locale sync skipped for ${controller.windowId}: '
            '$error',
          );
        }
      }
    }
  }

  /// Starts window lifecycle observation and removes stale entries.
  Future<void> initialize() async {
    if (!_enabled) return;
    _windowCloseListener ??= onWindowsChanged.listen((_) {
      unawaited(_calibrateWindows());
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
    return (await _platform.getAllWindows()).where((controller) {
      final args = parseArguments(controller.arguments);
      final key = args.reuseKey;
      return args.type == WindowType.module &&
          !_pendingWindows.containsKey(key) &&
          _readyWindows[key] == controller.windowId;
    }).toList();
  }

  Future<void> manageModuleWindow(String id, {required bool close}) async {
    if (!_enabled) return;
    for (final controller in await moduleWindows()) {
      if (controller.windowId != id) continue;
      await (close
              ? _platform.closeWindow(controller)
              : _platform.showWindow(controller))
          .timeout(_startupTimeout);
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

    if (_readyWindows.containsKey(key)) {
      final existingId = _readyWindows[key]!;
      final controllers = await _platform.getAllWindows();
      for (final c in controllers) {
        if (c.windowId == existingId) {
          try {
            await _platform.showWindow(c).timeout(_startupTimeout);
            _recordDiagnostic(
              key: key,
              arguments: c.arguments,
              controllerId: existingId,
              operation: 'reuse_window',
              stopwatch: stopwatch,
            );
            return existingId;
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
            final liveWindowIds = (await _platform.getAllWindows().timeout(
              _startupTimeout,
            )).map((controller) => controller.windowId).toSet();
            if (liveWindowIds.contains(existingId)) rethrow;
            _removeReadyWindow(key);
            break;
          }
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
    final creation = _platform.createWindow(config).then((controller) async {
      if (abandoned) {
        _unreadyWindowIds.add(controller.windowId);
        _windowStateVersion++;
        if (!await _closeFailedWindow(controller)) {
          _failedStartupWindows[key] = controller;
        }
      }
      return controller;
    });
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

    _unreadyWindowIds.add(controller.windowId);
    _windowStateVersion++;

    try {
      await _platform.waitUntilReady(controller).timeout(_startupTimeout);
      await _platform.showWindow(controller).timeout(_startupTimeout);
    } catch (error, stackTrace) {
      _removeReadyWindow(key);
      if (!await _closeFailedWindow(controller)) {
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
    final controllers = await _platform.getAllWindows();
    // A list captured before a concurrent mutation cannot replace newer state.
    if (version != _windowStateVersion) return;
    final liveIds = controllers
        .map((controller) => controller.windowId)
        .toSet();
    _unreadyWindowIds.retainWhere(liveIds.contains);
    final liveWindows = <String, String>{};
    for (final controller in controllers) {
      final arguments = parseArguments(controller.arguments);
      if (arguments.reuseKey case final key?) {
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
    final controllers = await _platform.getAllWindows();
    for (final controller in controllers) {
      final arguments = parseArguments(controller.arguments);
      if (arguments.type != WindowType.main) {
        try {
          await _platform.invokeMethod(
            controller,
            themeSelectionMethod,
            payload,
          );
        } catch (error) {
          debugPrint(
            '[multi-window] theme sync skipped for ${controller.windowId}: '
            '$error',
          );
        }
      }
    }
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
        if (error.code != 'CHANNEL_UNREGISTERED' &&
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
