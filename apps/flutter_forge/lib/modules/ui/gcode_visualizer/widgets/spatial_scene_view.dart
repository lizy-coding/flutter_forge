import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';
import '../domain/spatial_program.dart';

typedef SpatialSceneFactory = LinePathScene Function(LinePathData data);

/// The shared spatial viewport for standalone and synchronized comparison views.
class SpatialSceneView extends StatefulWidget {
  const SpatialSceneView({
    super.key,
    required this.program,
    required this.progress,
    this.createScene,
    this.height = 330,
    this.controlsBelow = false,
  });
  final SpatialProgram program;
  final ValueListenable<double> progress;
  final SpatialSceneFactory? createScene;
  final double height;
  final bool controlsBelow;
  @override
  State<SpatialSceneView> createState() => _SpatialSceneViewState();
}

class _SpatialSceneViewState extends State<SpatialSceneView> {
  late LinePathScene _scene;
  bool _ready = false, _pan = false;
  String? _error;
  double _scale = 1;
  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_positionChanged);
    _replaceScene();
  }

  @override
  void didUpdateWidget(covariant SpatialSceneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress != widget.progress) {
      oldWidget.progress.removeListener(_positionChanged);
      widget.progress.addListener(_positionChanged);
    }
    if (!identical(oldWidget.program, widget.program) ||
        oldWidget.createScene != widget.createScene) {
      _scene.dispose();
      _replaceScene();
    } else {
      _positionChanged();
    }
  }

  void _replaceScene() {
    _ready = false;
    _error = null;
    final data = LinePathData(
      widget.program.segments
          .map(
            (s) => SceneLineSegment(
              LinePoint3(s.start.x, s.start.y, s.start.z),
              LinePoint3(s.end.x, s.end.y, s.end.z),
              s.rapid ? const Color(0xfffb7185) : const Color(0xff4ade80),
            ),
          )
          .toList(),
    );
    _scene = widget.createScene?.call(data) ?? LinePathSceneRuntime(data);
    _positionChanged();
    unawaited(_initialize(_scene));
  }

  Future<void> _initialize(LinePathScene scene) async {
    try {
      await scene.initialize();
      if (mounted && identical(scene, _scene)) setState(() => _ready = true);
    } catch (error) {
      if (mounted && identical(scene, _scene)) {
        setState(() => _error = '$error');
      }
    }
  }

  void _positionChanged() {
    final p = widget.program.positionAt(widget.progress.value);
    _scene.setPosition(p.segmentIndex, p.fraction);
  }

  @override
  void dispose() {
    widget.progress.removeListener(_positionChanged);
    _scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controls = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final item in const [
          (LinePathView.perspective, '立体'),
          (LinePathView.top, '俯视 XY'),
          (LinePathView.front, '正视 XZ'),
          (LinePathView.side, '侧视 YZ'),
        ])
          OutlinedButton(
            key: ValueKey('spatial-view-${item.$1.name}'),
            onPressed: () => _scene.setView(item.$1),
            child: Text(item.$2),
          ),
        IconButton(
          tooltip: '缩小',
          onPressed: () => _scene.zoom(.4),
          icon: const Icon(Icons.zoom_out),
        ),
        IconButton(
          tooltip: '放大',
          onPressed: () => _scene.zoom(-.4),
          icon: const Icon(Icons.zoom_in),
        ),
        IconButton(
          key: const Key('spatial-fit'),
          tooltip: '适配场景',
          onPressed: _scene.fit,
          icon: const Icon(Icons.fit_screen),
        ),
        OutlinedButton(
          onPressed: () => setState(() => _pan = !_pan),
          child: Text(_pan ? '拖动：平移' : '拖动：旋转'),
        ),
      ],
    );
    final canvas = SizedBox(
      height: widget.height,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff111c2e), Color(0xff07101d)],
          ),
        ),
        child: Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              _scene.zoom(event.scrollDelta.dy * .003);
            }
          },
          child: GestureDetector(
            key: const Key('spatial-scene'),
            onScaleStart: (_) => _scale = 1,
            onScaleUpdate: (details) {
              if (details.pointerCount > 1) {
                _scene.zoom((1 - details.scale / _scale) * 3);
                _scene.pan(details.focalPointDelta);
              } else if (_pan) {
                _scene.pan(details.focalPointDelta);
              } else {
                _scene.orbit(details.focalPointDelta);
              }
              _scale = details.scale;
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                KeyedSubtree(key: ObjectKey(_scene), child: _scene.buildView()),
                const Positioned(
                  left: 10,
                  top: 8,
                  child: Text(
                    'X 红  ·  Y 绿  ·  Z 蓝\n粉色快移 · 绿色进给 · 黄色刀头',
                    style: TextStyle(color: Color(0xffcbd5e1), fontSize: 11),
                  ),
                ),
                if (!_ready && _error == null)
                  const Center(child: CircularProgressIndicator()),
                ListenableBuilder(
                  listenable: _scene.rendering,
                  builder: (context, _) {
                    final error = _error ?? _scene.rendering.metrics.lastError;
                    return error == null
                        ? const SizedBox()
                        : Center(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              color: const Color(0xdd111827),
                              child: Text(
                                '三维场景不可用\n$error',
                                style: const TextStyle(
                                  color: Color(0xfffda4af),
                                ),
                              ),
                            ),
                          );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return RepaintBoundary(
      key: const Key('spatial-scene-boundary'),
      child: Column(
        children: widget.controlsBelow
            ? [canvas, const SizedBox(height: 8), controls]
            : [controls, const SizedBox(height: 8), canvas],
      ),
    );
  }
}
