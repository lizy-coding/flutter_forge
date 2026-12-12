import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import '../domain/spatial_program.dart';

class SpatialPlaybackController extends ChangeNotifier {
  SpatialPlaybackController({
    required TickerProvider vsync,
    String initialSource = spatialSample,
  }) {
    _animation = AnimationController(vsync: vsync)
      ..addListener(_tick)
      ..addStatusListener(_status);
    program = SpatialProgramParser().parse(initialSource);
    _updateDuration();
    _tick();
  }
  late final AnimationController _animation;
  late SpatialProgram program;
  final progress = ValueNotifier(0.0);
  final activeLine = ValueNotifier(0);
  bool playing = false;
  bool _disposed = false;
  SpatialPosition get position => program.positionAt(progress.value);
  void load(String source) {
    if (_disposed) return;
    _animation.stop();
    playing = false;
    program = SpatialProgramParser().parse(source);
    _updateDuration();
    _animation.value = 0;
    _tick();
    notifyListeners();
  }

  void _updateDuration() {
    // Constant visual speed in mm/s; no controller timing or acceleration model.
    _animation.duration = Duration(
      milliseconds: (program.length / 20 * 1000).ceil().clamp(1, 86400000),
    );
  }

  void _tick() {
    if (_disposed) return;
    progress.value = _animation.value;
    activeLine.value = position.sourceLine;
  }

  void _status(AnimationStatus status) {
    if (_disposed || status != AnimationStatus.completed) return;
    playing = false;
    notifyListeners();
  }

  void play() {
    if (_disposed || program.segments.isEmpty) return;
    if (progress.value >= 1) _animation.value = 0;
    playing = true;
    _animation.forward();
    notifyListeners();
  }

  void pause() {
    if (_disposed || !playing) return;
    playing = false;
    _animation.stop();
    notifyListeners();
  }

  void seek(double value) {
    if (_disposed || !value.isFinite) return;
    final resume = playing;
    _animation.value = value.clamp(0.0, 1.0);
    if (resume && value < 1) _animation.forward();
  }

  void reset() {
    if (_disposed) return;
    pause();
    seek(0);
  }

  @override
  void dispose() {
    _disposed = true;
    _animation.dispose();
    progress.dispose();
    activeLine.dispose();
    super.dispose();
  }
}
