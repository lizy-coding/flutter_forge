import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:gcode_core/gcode_core.dart';

import '../data/bounded_gcode_reader.dart'
    show GcodeDocumentRead, gcodeFileError;

const _kDefaultSample = '''
; Flutter G-code visualizer sample
G0 X0 Y0
G1 X80 Y0 F1200
G1 X80 Y50
G1 X20 Y50
G1 X20 Y20
G1 X60 Y20
G0 X0 Y0
''';

const _kGcodeFileExtensions = [
  'gcode',
  'gco',
  'nc',
  'ngc',
  'tap',
  'cnc',
  'txt',
];

class GcodePlayerController extends ChangeNotifier {
  GcodePlayerController({
    required TickerProvider vsync,
    FilePickerService? filePicker,
    Stream<GcodeLoadSnapshot> Function(GcodeLineReader)? loadSnapshots,
  }) : _filePicker = filePicker ?? createFilePickerService(),
       _loadSnapshots = loadSnapshots ?? _defaultLoadSnapshots {
    _animationController =
        AnimationController(vsync: vsync, duration: const Duration(seconds: 5))
          ..addListener(_onAnimationTick)
          ..addStatusListener(_onAnimationStatusChanged);
  }

  late final AnimationController _animationController;
  final FilePickerService _filePicker;
  final Stream<GcodeLoadSnapshot> Function(GcodeLineReader) _loadSnapshots;
  StreamSubscription<GcodeLoadSnapshot>? _loadSubscription;
  Completer<void>? _loadCompletion;
  bool _disposed = false;
  bool _picking = false;
  GcodeDocumentRead? _reading;
  bool get readingDocument => _reading != null;

  void cancelDocumentRead() => _reading?.cancel();

  static Stream<GcodeLoadSnapshot> _defaultLoadSnapshots(
    GcodeLineReader reader,
  ) {
    final pipeline = GcodeReadlinePipeline(
      options: const GcodeReadlineOptions(
        snapshotBatchSize: 2000,
        previewLimit: 2000,
        minimumSnapshotInterval: Duration(milliseconds: 100),
      ),
    );
    if (reader is FileGcodeLineReader) {
      return pipeline.loadFileInBackground(reader.path);
    }
    if (reader is StringGcodeLineReader) {
      return pipeline.loadStringInBackground(reader.source);
    }
    return pipeline.load(reader);
  }

  String _source = _kDefaultSample.trim();
  GcodeParseResult? _parseResult;
  List<ToolpathSegment> _segments = [];
  int _currentCommandIndex = -1;
  bool _isPlaying = false;
  GcodeLoadStage _loadStage = GcodeLoadStage.idle;
  double _progress = 0;
  double _speedMultiplier = 1.0;
  int _linesRead = 0;
  int _parseGeneration = 0;
  String _loadMessage = '';
  final List<String> _logs = [];
  final ValueNotifier<double> playback = ValueNotifier(0);
  final ValueNotifier<int> commandSelection = ValueNotifier(-1);
  int? _seekFrame;
  double? _pendingSeek;
  bool _applyingSeek = false;
  int _commandCount = 0;
  int _errorCount = 0;
  int _segmentCount = 0;
  GcodeBounds? bounds;
  bool _previewInstalled = false;
  Map<int, int> _commandIndices = {};
  List<GcodeCommand>? _indexedCommands;

  String get source => _source;
  int _importRevision = 0;
  int get importRevision => _importRevision;
  bool _streamingFile = false;
  bool get streamingFile => _streamingFile;
  GcodeParseResult? get parseResult => _parseResult;
  List<ToolpathSegment> get segments => _segments;
  int get currentCommandIndex => _currentCommandIndex;
  bool get isPlaying => _isPlaying;
  GcodeLoadStage get loadStage => _loadStage;
  double get progress => _progress;
  double get speedMultiplier => _speedMultiplier;
  int get linesRead => _linesRead;
  String get loadMessage => _loadMessage;
  List<String> get logs => List.unmodifiable(_logs);

  int get totalCommands => _commandCount;
  int get errorCount => _errorCount;
  int get totalSegments => _segmentCount;

  ToolpathSegment? get currentSegment {
    if (_segments.isEmpty) return null;
    final totalSegments = _segments.length;
    final idx = (_progress * totalSegments).floor().clamp(0, totalSegments - 1);
    return _segments[idx];
  }

  double get currentSegmentProgress {
    if (_segments.isEmpty) return 0;
    final totalSegments = _segments.length;
    final currentSegFloat = _progress * totalSegments;
    final currentSegIndex = currentSegFloat.floor().clamp(0, totalSegments - 1);
    return (currentSegFloat - currentSegIndex).clamp(0.0, 1.0);
  }

  void updateSource(String value) {
    if (_disposed) return;
    cancelDocumentRead();
    _source = value;
    notifyListeners();
  }

  Future<void> parse() {
    return _loadFromReader(StringGcodeLineReader(_source));
  }

  Future<void> loadFilePath(String path) {
    if (_disposed) return Future.value();
    final normalizedPath = FileGcodeLineReader.normalizePath(path);
    if (normalizedPath.isEmpty) {
      ++_parseGeneration;
      _cancelLoad();
      _loadStage = GcodeLoadStage.failed;
      _loadMessage = '文件路径为空';
      _addLog(_loadMessage);
      notifyListeners();
      return Future.value();
    }
    _loadMessage = '准备读取: $normalizedPath';
    _addLog(_loadMessage);
    return _loadFromReader(FileGcodeLineReader(normalizedPath));
  }

  Future<String?> pickFilePathAndLoad() async {
    if (_disposed || _picking) return null;
    _picking = true;
    var generation = _parseGeneration;
    _loadMessage = '打开文件选择器';
    _addLog(_loadMessage);
    notifyListeners();

    try {
      final pickedFile = await _filePicker.pickFile(
        allowedExtensions: _kGcodeFileExtensions,
        title: '选择 G-code 文件',
        message: '选择用于解析和绘制刀路的 G-code 文件',
      );
      if (_disposed || generation != _parseGeneration) return null;
      if (pickedFile == null) {
        if (_loadStage == GcodeLoadStage.failed) {
          _loadStage = _parseResult == null
              ? GcodeLoadStage.idle
              : GcodeLoadStage.ready;
        }
        _loadMessage = '已取消选择文件';
        _addLog(_loadMessage);
        notifyListeners();
        return null;
      }

      if (!pickedFile.hasLocalPath) {
        generation = ++_parseGeneration;
        _cancelLoad();
        final reading = _reading = GcodeDocumentRead();
        _loadStage = GcodeLoadStage.reading;
        _loadMessage = '读取所选文档（上限 1 MiB）';
        notifyListeners();
        final text = await reading.read(pickedFile);
        if (_disposed || generation != _parseGeneration) return null;
        _reading = null;
        if (text == null) {
          _loadStage = _parseResult == null
              ? GcodeLoadStage.idle
              : GcodeLoadStage.ready;
          _loadMessage = '已取消读取';
          notifyListeners();
          return null;
        }
        _source = text;
        _importRevision++;
        await parse();
        // A document handle cannot be reused in the manual path field.
        return null;
      }
      final path = pickedFile.path;
      final load = loadFilePath(path);
      final loadGeneration = _parseGeneration;
      await load;
      if (_disposed || loadGeneration != _parseGeneration) return null;
      return FileGcodeLineReader.normalizePath(path);
    } catch (error) {
      if (_disposed || generation != _parseGeneration) return null;
      _reading = null;
      _loadStage = GcodeLoadStage.failed;
      _loadMessage = gcodeFileError(error);
      _addLog(_loadMessage);
      notifyListeners();
      return null;
    } finally {
      _picking = false;
    }
  }

  // Parse the same bytes that the editor displays. Keep large files on the
  // streaming pipeline so they never become a single TextField value.
  Stream<GcodeLoadSnapshot> _importFile(
    FileGcodeLineReader reader,
    bool Function() isCurrent,
  ) async* {
    final large = await File(reader.path).length() > maxGcodeFileBytes;
    if (!isCurrent()) return;
    final text = large ? '' : await readBoundedGcodeFile(reader.path);
    if (!isCurrent()) return;
    _source = text;
    _streamingFile = large;
    _importRevision++;
    notifyListeners();
    if (!isCurrent()) return;
    yield* _loadSnapshots(large ? reader : StringGcodeLineReader(text));
  }

  Future<void> _loadFromReader(GcodeLineReader reader) {
    if (_disposed) return Future.value();
    final generation = ++_parseGeneration;
    if (reader is StringGcodeLineReader) _streamingFile = false;
    _cancelLoad();
    _cancelPendingSeek();
    _commandCount = _errorCount = _segmentCount = 0;
    _previewInstalled = false;
    _segments = [];
    _parseResult = null;
    _indexedCommands = null;
    _commandIndices.clear();
    bounds = null;
    final completion = _loadCompletion = Completer<void>();
    _setCurrentCommandIndex(-1);
    _progress = 0;
    _isPlaying = false;
    _animationController.stop();
    _animationController.value = 0;
    _loadStage = GcodeLoadStage.reading;
    _linesRead = 0;
    _loadMessage = '开始逐行读取';
    notifyListeners();

    bool isCurrent() => !_disposed && generation == _parseGeneration;
    void fail(Object error) {
      if (!isCurrent()) return;
      _loadStage = GcodeLoadStage.failed;
      _loadMessage = reader is FileGcodeLineReader
          ? gcodeFileError(error)
          : '读取失败: $error';
      _addLog(_loadMessage);
      notifyListeners();
    }

    void finish() {
      if (identical(_loadCompletion, completion)) {
        _loadCompletion = null;
        _loadSubscription = null;
      }
      if (!completion.isCompleted) completion.complete();
    }

    // A listener may synchronously start another load.
    if (!isCurrent()) return completion.future;
    try {
      final snapshots = reader is FileGcodeLineReader
          ? _importFile(reader, isCurrent)
          : _loadSnapshots(reader);
      final subscription = snapshots.listen(
        (snapshot) {
          if (!isCurrent()) return;
          _loadStage = snapshot.stage;
          _linesRead = snapshot.linesRead;
          _commandCount = snapshot.commandCount;
          _errorCount = snapshot.errorCount;
          _segmentCount = snapshot.segmentCount;
          if (snapshot.stage != GcodeLoadStage.parsing || !_previewInstalled) {
            _previewInstalled = snapshot.previewLineLimit != null;
            _parseResult = snapshot.toParseResult();
            _segments = snapshot.segments;
            bounds = snapshot.bounds;
            if (!identical(_indexedCommands, snapshot.commands)) {
              _indexedCommands = snapshot.commands;
              _commandIndices = {
                for (var i = 0; i < snapshot.commands.length; i++)
                  snapshot.commands[i].lineNumber: i,
              };
            }
          }
          _loadMessage = snapshot.previewLineLimit != null
              ? '${snapshot.message}（仅显示前 ${snapshot.previewLineLimit} 行预览，完成后显示全部）'
              : snapshot.message;
          if (snapshot.stage == GcodeLoadStage.ready) {
            _addLog(
              '逐行解析完成: ${snapshot.commands.length} 条指令, '
              '${snapshot.errors.length} 个错误, ${snapshot.linesRead} 行',
            );
          } else if (snapshot.stage == GcodeLoadStage.failed) {
            if (reader is FileGcodeLineReader) {
              _loadMessage = gcodeFileError(snapshot.message);
            }
            _addLog(_loadMessage);
          }
          notifyListeners();
        },
        onError: (Object error) {
          fail(error);
          if (isCurrent()) _cancelLoad();
          finish();
        },
        onDone: finish,
      );
      if (isCurrent() && !completion.isCompleted) {
        _loadSubscription = subscription;
      } else {
        _releaseSubscription(subscription);
      }
    } catch (error) {
      fail(error);
      finish();
    }
    return completion.future;
  }

  void _cancelLoad() {
    _reading?.cancel();
    _reading = null;
    final subscription = _loadSubscription;
    final completion = _loadCompletion;
    _loadSubscription = null;
    _loadCompletion = null;
    if (completion != null && !completion.isCompleted) completion.complete();
    if (subscription != null) _releaseSubscription(subscription);
  }

  void _releaseSubscription(
    StreamSubscription<GcodeLoadSnapshot> subscription,
  ) {
    unawaited(
      subscription.cancel().catchError((Object error) {
        debugPrint('G-code stream cleanup failed: $error');
      }),
    );
  }

  void play() {
    if (_disposed) return;
    _flushPendingSeek();
    if (_segments.isEmpty) return;
    if (_progress >= 1.0) {
      _progress = 0;
      _animationController.value = 0;
    }
    _isPlaying = true;
    _animationController.duration = Duration(
      milliseconds: (5000 / _speedMultiplier).round(),
    );
    _animationController.forward(from: _progress);
    _addLog('开始播放');
    notifyListeners();
  }

  void pause() {
    if (_disposed) return;
    _flushPendingSeek();
    _isPlaying = false;
    _animationController.stop();
    _addLog('暂停播放 (进度: ${(_progress * 100).toStringAsFixed(1)}%)');
    notifyListeners();
  }

  void reset() {
    if (_disposed) return;
    _cancelPendingSeek();
    _isPlaying = false;
    _progress = 0;
    _setCurrentCommandIndex(-1);
    _animationController.stop();
    _animationController.value = 0;
    _loadStage = _parseResult == null
        ? GcodeLoadStage.idle
        : GcodeLoadStage.ready;
    _addLog('重置');
    notifyListeners();
  }

  void setSpeed(double value) {
    if (_disposed) return;
    _speedMultiplier = value;
    if (_isPlaying) {
      _animationController.stop();
      play();
    }
    notifyListeners();
  }

  void seek(double value) {
    if (_disposed || !value.isFinite) return;
    _pendingSeek = value.clamp(0.0, 1.0);
    _seekFrame ??= SchedulerBinding.instance.scheduleFrameCallback((_) {
      _seekFrame = null;
      _flushPendingSeek();
    });
  }

  void _cancelPendingSeek() {
    if (_seekFrame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(_seekFrame!);
    }
    _seekFrame = null;
    _pendingSeek = null;
  }

  void _flushPendingSeek() {
    final next = _pendingSeek;
    _cancelPendingSeek();
    if (next == null || _disposed) return;
    final resume = _isPlaying && next < 1;
    _isPlaying = resume;
    _applyingSeek = true;
    try {
      _animationController.value = next;
      if (resume) _animationController.forward();
    } finally {
      _applyingSeek = false;
    }
  }

  void loadSample() {
    if (_disposed) return;
    _source = _kDefaultSample.trim();
    _addLog('加载示例 G-code');
    notifyListeners();
  }

  void _onAnimationTick() {
    if (_disposed) return;
    _progress = _animationController.value;
    _updateCurrentCommandIndex();
    playback.value = _progress;
  }

  void _onAnimationStatusChanged(AnimationStatus status) {
    if (_disposed || _applyingSeek) return;
    if (status != AnimationStatus.completed) return;
    _isPlaying = false;
    _progress = 1.0;
    _updateCurrentCommandIndex();
    _addLog('播放完成');
    notifyListeners();
  }

  void _updateCurrentCommandIndex() {
    if (_segments.isEmpty) {
      _setCurrentCommandIndex(-1);
      return;
    }
    final totalSegments = _segments.length;
    final idx = (_progress * totalSegments).floor().clamp(0, totalSegments - 1);
    final cmd = _segments[idx].command;
    final cmdIdx = _commandIndices[cmd.lineNumber] ?? -1;
    _setCurrentCommandIndex(cmdIdx);
  }

  void _setCurrentCommandIndex(int value) {
    _currentCommandIndex = value;
    commandSelection.value = value;
  }

  void _addLog(String message) {
    _logs.add(
      '[${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}:${DateTime.now().second.toString().padLeft(2, '0')}] $message',
    );
    if (_logs.length > 50) {
      _logs.removeAt(0);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_parseGeneration;
    _cancelLoad();
    _cancelPendingSeek();
    _animationController.dispose();
    playback.dispose();
    commandSelection.dispose();
    _previewInstalled = false;
    _segments = [];
    _parseResult = null;
    _indexedCommands = null;
    _commandIndices.clear();
    bounds = null;
    super.dispose();
  }
}
