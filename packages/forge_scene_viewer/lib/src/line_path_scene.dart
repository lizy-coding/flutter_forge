import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'scene_camera_controller.dart';
import 'scene_render_controller.dart';
import 'scene_render_surface.dart';

enum LinePathView { perspective, top, front, side }

enum LinePathSceneState { idle, initializing, ready, failed, disposed }

class LinePoint3 {
  const LinePoint3(this.x, this.y, this.z);
  final double x, y, z;
}

class SceneLineSegment {
  const SceneLineSegment(this.start, this.end, this.color);
  final LinePoint3 start, end;
  final Color color;
}

class LinePathData {
  LinePathData(List<SceneLineSegment> segments)
    : segments = List.unmodifiable(segments) {
    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = double.negativeInfinity,
        maxY = double.negativeInfinity,
        maxZ = double.negativeInfinity;
    for (final segment in this.segments) {
      for (final point in [segment.start, segment.end]) {
        if (![point.x, point.y, point.z].every((v) => v.isFinite)) {
          throw ArgumentError('Line coordinates must be finite.');
        }
        minX = math.min(minX, point.x);
        maxX = math.max(maxX, point.x);
        minY = math.min(minY, point.y);
        maxY = math.max(maxY, point.y);
        minZ = math.min(minZ, point.z);
        maxZ = math.max(maxZ, point.z);
      }
    }
    center = segments.isEmpty
        ? const LinePoint3(0, 0, 0)
        : LinePoint3(
            minX / 2 + maxX / 2,
            minY / 2 + maxY / 2,
            minZ / 2 + maxZ / 2,
          );
    final span = segments.isEmpty
        ? 0.0
        : math.max(maxX - minX, math.max(maxY - minY, maxZ - minZ));
    if (!span.isFinite) {
      throw ArgumentError('Line coordinate span must be representable.');
    }
    scale = segments.isEmpty ? 1 : 2 / math.max(1e-6, span);
    if (!scale.isFinite ||
        scale <= 0 ||
        ![center.x, center.y, center.z].every((v) => v.isFinite)) {
      throw ArgumentError('Line normalization must be finite and positive.');
    }
    for (final segment in this.segments) {
      world(segment.start);
      world(segment.end);
    }
  }
  final List<SceneLineSegment> segments;
  late final LinePoint3 center;
  late final double scale;

  // Input Z-up to the scene camera's Y-up, positive-forward convention.
  LinePoint3 world(LinePoint3 p) {
    final point = LinePoint3(
      (p.x - center.x) * scale,
      (p.z - center.z) * scale,
      (p.y - center.y) * scale,
    );
    const maxFloat32 = 3.4028234663852886e38;
    if (![
      point.x,
      point.y,
      point.z,
    ].every((v) => v.isFinite && v.abs() <= maxFloat32)) {
      throw ArgumentError(
        'Normalized line coordinates must be finite and representable by Float32.',
      );
    }
    return point;
  }
}

abstract interface class LinePathScene {
  SceneRenderController get rendering;
  Future<void> initialize();
  Widget buildView();
  void setPosition(int segmentIndex, double fraction);
  void setView(LinePathView view);
  void orbit(Offset delta);
  void pan(Offset delta);
  void zoom(double delta);
  void fit();

  /// The line-batch geometry construction count, excluding the marker sphere.
  int get geometryBuilds;
  void dispose();
}

/// A batched GPU line scene. Camera and progress changes reuse model buffers.
///
/// Initialization failure is terminal for an instance. Partial model ownership
/// is cleared before the error completes; create a new instance to retry.
class LinePathSceneRuntime implements LinePathScene {
  LinePathSceneRuntime(this.data) {
    camera.setPose(yaw: .65);
  }
  final LinePathData data;
  final SceneCameraController camera = SceneCameraController();
  @override
  late final SceneRenderController rendering = SceneRenderController(
    camera: camera,
  );
  Scene? _scene;
  final _nodes = <Node>[];
  final _batches = <(_PrefixLines, List<int>)>[];
  Node? _head, _partial;
  UnlitMaterial? _partialMaterial;
  Future<void>? _initializing;
  LinePathSceneState _state = LinePathSceneState.idle;
  LinePathSceneState get initializationState => _state;
  bool get _inactive =>
      _state == LinePathSceneState.failed ||
      _state == LinePathSceneState.disposed;

  /// CPU-side model ownership, not a measurement of native GPU reclamation.
  ({int nodes, int batches, bool sceneAttached}) get retainedModel => (
    nodes: _nodes.length,
    batches: _batches.length,
    sceneAttached: _scene != null,
  );
  int _index = 0;
  double _fraction = 0;
  int _geometryBuilds = 0;
  LinePathView _view = LinePathView.perspective;
  final _pan = vm.Vector3.zero();
  @override
  int get geometryBuilds => _geometryBuilds;
  late final Widget _surface = SceneRenderSurface(
    controller: rendering,
    render: _render,
  );

  @override
  Future<void> initialize() {
    if (_state == LinePathSceneState.disposed) {
      return Future.error(StateError('Line scene is disposed.'));
    }
    return _initializing ??= _initialize();
  }

  Future<void> _initialize() async {
    _state = LinePathSceneState.initializing;
    try {
      await Scene.initializeStaticResources();
      if (_state == LinePathSceneState.disposed) return;
      _scene = Scene();
      final all = <double>[];
      final groups = <Color, (List<double>, List<int>)>{};
      for (var i = 0; i < data.segments.length; i++) {
        final line = data.segments[i];
        final a = data.world(line.start), b = data.world(line.end);
        final coordinates = [a.x, a.y, a.z, b.x, b.y, b.z];
        all.addAll(coordinates);
        final group = groups.putIfAbsent(
          line.color,
          () => (<double>[], <int>[]),
        );
        group.$1.addAll(coordinates);
        group.$2.add(i);
      }
      if (all.isNotEmpty) {
        _addLines(all, const Color(0xff526173), .006);
        for (final entry in groups.entries) {
          final geometry = _PrefixLines(
            LineSegmentData(positions: Float32List.fromList(entry.value.$1)),
            width: .014,
          );
          _geometryBuilds++;
          _add(Node(mesh: Mesh(geometry, _material(entry.key))));
          _batches.add((geometry, entry.value.$2));
        }
      }
      final origin = data.world(const LinePoint3(0, 0, 0));
      final grid = <double>[];
      for (var i = -6; i <= 6; i++) {
        final v = i / 5;
        grid.addAll([-1.2, origin.y - .005, v, 1.2, origin.y - .005, v]);
        grid.addAll([v, origin.y - .005, -1.2, v, origin.y - .005, 1.2]);
      }
      _addLines(grid, const Color(0xff263447), .002);
      _addLines(
        [origin.x, origin.y, origin.z, origin.x + .6, origin.y, origin.z],
        const Color(0xfff87171),
        .009,
      );
      _addLines(
        [origin.x, origin.y, origin.z, origin.x, origin.y, origin.z + .6],
        const Color(0xff4ade80),
        .009,
      );
      _addLines(
        [origin.x, origin.y, origin.z, origin.x, origin.y + .6, origin.z],
        const Color(0xff60a5fa),
        .009,
      );
      final partialGeometry = LineSegmentsGeometry(
        LineSegmentData(positions: Float32List.fromList([0, 0, 0, 0, 0, 1])),
        width: .016,
      );
      _geometryBuilds++;
      _partialMaterial = _material(const Color(0xff4ade80));
      _partial = _add(Node(mesh: Mesh(partialGeometry, _partialMaterial!)));
      _head = _add(
        Node(
          mesh: Mesh(
            SphereGeometry(radius: .035, segments: 12, rings: 8),
            _material(const Color(0xfffbbf24)),
          ),
        ),
      );
      _applyPosition();
      _state = LinePathSceneState.ready;
      rendering.markReady();
    } catch (error) {
      _releaseModel();
      if (_state != LinePathSceneState.disposed) {
        _state = LinePathSceneState.failed;
        rendering.reportError(error);
      }
      rethrow;
    }
  }

  UnlitMaterial _material(Color color) =>
      UnlitMaterial()
        ..baseColorFactor = vm.Vector4(color.r, color.g, color.b, color.a);
  Node _add(Node node) {
    _nodes.add(node);
    _scene!.add(node);
    return node;
  }

  void _addLines(List<double> positions, Color color, double width) {
    final geometry = LineSegmentsGeometry(
      LineSegmentData(positions: Float32List.fromList(positions)),
      width: width,
    );
    _geometryBuilds++;
    _add(Node(mesh: Mesh(geometry, _material(color))));
  }

  @override
  Widget buildView() => _surface;
  @override
  void setPosition(int segmentIndex, double fraction) {
    if (_inactive) return;
    if (!fraction.isFinite) throw ArgumentError.value(fraction, 'fraction');
    _index = data.segments.isEmpty
        ? 0
        : segmentIndex.clamp(0, data.segments.length - 1);
    _fraction = fraction.clamp(0.0, 1.0);
    if (_scene != null) _applyPosition();
    rendering.requestFrame('路径进度');
  }

  void _applyPosition() {
    final completed = _index + (_fraction >= 1 ? 1 : 0);
    for (final (geometry, indices) in _batches) {
      var low = 0, high = indices.length;
      while (low < high) {
        final mid = (low + high) ~/ 2;
        if (indices[mid] < completed) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      geometry.visibleCount = low;
    }
    final partial = _partial, head = _head;
    if (partial == null || head == null) return;
    head.visible = data.segments.isNotEmpty;
    partial.visible =
        data.segments.isNotEmpty && _fraction > 0 && _fraction < 1;
    if (data.segments.isEmpty) return;
    final segment = data.segments[_index];
    final a = data.world(segment.start), b = data.world(segment.end);
    final start = vm.Vector3(a.x, a.y, a.z), end = vm.Vector3(b.x, b.y, b.z);
    head.position = start + (end - start) * _fraction;
    final delta = end - start;
    if (delta.length2 > 1e-12) {
      partial.position = start;
      partial.rotation = vm.Quaternion.fromTwoVectors(
        vm.Vector3(0, 0, 1),
        delta.normalized(),
      );
      partial.scale = vm.Vector3(
        1,
        1,
        delta.length * math.max(_fraction, 1e-6),
      );
      _partialMaterial!.baseColorFactor = vm.Vector4(
        segment.color.r,
        segment.color.g,
        segment.color.b,
        1,
      );
    } else {
      partial.visible = false;
    }
  }

  @override
  void setView(LinePathView view) {
    if (_inactive) return;
    _view = view;
    rendering.requestFrame('视图');
  }

  @override
  void orbit(Offset delta) {
    if (_inactive) return;
    _view = LinePathView.perspective;
    camera.dragBy(delta);
  }

  @override
  void pan(Offset delta) {
    if (_inactive) return;
    final amount = camera.distance * .0015;
    final active = _buildCamera();
    final right = active.up.cross(active.forward).normalized();
    final up = active.forward.cross(right).normalized();
    _pan.add(right * (-delta.dx * amount) + up * (delta.dy * amount));
    rendering.requestFrame('平移');
  }

  @override
  void zoom(double delta) {
    if (!_inactive) camera.zoomBy(delta);
  }

  @override
  void fit() {
    if (_inactive) return;
    _pan.setZero();
    _view = LinePathView.perspective;
    camera.setPose(yaw: .65);
  }

  Offset? project(LinePoint3 point, Size size) {
    final p = data.world(point);
    return _buildCamera().worldToScreen(vm.Vector3(p.x, p.y, p.z), size);
  }

  Camera _buildCamera() {
    vm.Vector3 offset;
    vm.Vector3 up = vm.Vector3(0, 1, 0);
    final d = camera.distance;
    switch (_view) {
      case LinePathView.perspective:
        offset = vm.Vector3(
          math.sin(camera.yaw) * math.cos(camera.pitch) * d,
          math.sin(camera.pitch) * d,
          math.cos(camera.yaw) * math.cos(camera.pitch) * d,
        );
      case LinePathView.top:
        offset = vm.Vector3(0, d, 0);
        up = vm.Vector3(0, 0, 1);
      case LinePathView.front:
        offset = vm.Vector3(0, 0, -d);
      case LinePathView.side:
        offset = vm.Vector3(d, 0, 0);
    }
    final perspective = PerspectiveCamera(
      position: _pan + offset,
      target: _pan,
      up: up,
    );
    return _view == LinePathView.perspective
        ? perspective
        : _OrthographicCamera(perspective, camera.distance * .38);
  }

  void _render(Canvas canvas, Size size, double dpr) {
    final scene = _scene;
    if (_state != LinePathSceneState.ready || scene == null) return;
    final active = _buildCamera();
    rendering.measureRender(
      () => scene.render(
        active,
        canvas,
        viewport: Offset.zero & size,
        pixelRatio: dpr,
      ),
      specification: {
        'path': 'batched spatial lines / Flutter Scene GPU',
        'view': _view.name,
        'segments': data.segments.length,
        'geometry_builds': _geometryBuilds,
        'logical_width': size.width,
        'logical_height': size.height,
        'device_pixel_ratio': dpr,
      },
    );
  }

  @override
  void dispose() {
    if (_state == LinePathSceneState.disposed) return;
    _state = LinePathSceneState.disposed;
    rendering.dispose();
    _releaseModel();
    camera.dispose();
  }

  void _releaseModel() {
    final scene = _scene;
    final nodes = List<Node>.of(_nodes);
    _scene = null;
    _nodes.clear();
    _batches.clear();
    _head = _partial = null;
    _partialMaterial = null;
    for (final node in nodes) {
      scene?.remove(node);
    }
  }
}

// The dependency has no prefix-count setter. Only the draw count changes;
// construction-time instance buffers and bounds remain owned by its geometry.
class _PrefixLines extends LineSegmentsGeometry {
  _PrefixLines(super.segments, {super.width});
  int visibleCount = 0;
  @override
  void draw(dynamic pass, {int instanceCount = 1}) {
    if (visibleCount > 0) pass.drawIndexed(6, instanceCount: visibleCount);
  }
}

class _OrthographicCamera extends Camera {
  _OrthographicCamera(this.view, double halfHeight)
    : projection = _OrthographicProjection(halfHeight);
  final PerspectiveCamera view;
  @override
  vm.Vector3 get position => view.position;
  @override
  vm.Vector3 get forward => view.forward;
  @override
  vm.Vector3 get up => view.up;
  @override
  final CameraProjection projection;
  @override
  vm.Matrix4 getViewMatrix() => view.getViewMatrix();
}

class _OrthographicProjection extends CameraProjection {
  _OrthographicProjection(this.halfHeight);
  final double halfHeight;
  @override
  vm.Matrix4 getProjectionMatrix(double aspectRatio, {vm.Vector2? jitter}) =>
      vm.Matrix4.zero()
        ..setEntry(0, 0, 1 / (halfHeight * aspectRatio))
        ..setEntry(1, 1, 1 / halfHeight)
        ..setEntry(2, 2, 1 / (1000 - .1))
        ..setEntry(2, 3, -.1 / (1000 - .1))
        ..setEntry(3, 3, 1);
}
