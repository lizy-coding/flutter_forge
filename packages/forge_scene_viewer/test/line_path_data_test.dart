import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';

void main() {
  test('normalization preserves Z-up and gives exact XY ground projection', () {
    final data = LinePathData(const [
      SceneLineSegment(
        LinePoint3(0, 0, 0),
        LinePoint3(10, 20, 30),
        Color(0xff00ff00),
      ),
    ]);
    final a = data.world(const LinePoint3(0, 0, 0)),
        b = data.world(const LinePoint3(10, 20, 30));
    expect(b.x - a.x, closeTo(2 / 3, 1e-9));
    expect(b.y - a.y, closeTo(2, 1e-9));
    expect(b.z - a.z, closeTo(4 / 3, 1e-9));
    expect(() => data.segments.clear(), throwsUnsupportedError);
  });
  test('invalid and empty line scenes have explicit behavior', () {
    expect(LinePathData([]).world(const LinePoint3(0, 0, 0)).z, 0);
    expect(
      () => LinePathData([
        const SceneLineSegment(
          LinePoint3(double.nan, 0, 0),
          LinePoint3(0, 0, 1),
          Color(0xff00ff00),
        ),
      ]),
      throwsArgumentError,
    );
  });
  test(
    'orthographic XY projection has X right, Y up and no Z displacement',
    () {
      final scene = LinePathSceneRuntime(
        LinePathData(const [
          SceneLineSegment(
            LinePoint3(0, 0, 0),
            LinePoint3(10, 20, 30),
            Color(0xff00ff00),
          ),
        ]),
      );
      scene.setView(LinePathView.top);
      const size = Size(600, 400);
      final origin = scene.project(const LinePoint3(0, 0, 0), size)!;
      expect(
        scene.project(const LinePoint3(10, 0, 0), size)!.dx,
        greaterThan(origin.dx),
      );
      expect(
        scene.project(const LinePoint3(0, 10, 0), size)!.dy,
        lessThan(origin.dy),
      );
      expect(scene.project(const LinePoint3(0, 0, 10), size), origin);
      scene.setView(LinePathView.perspective);
      final before = scene.project(const LinePoint3(0, 0, 0), size);
      scene.orbit(const Offset(30, 10));
      expect(scene.project(const LinePoint3(0, 0, 0), size), isNot(before));
      scene.fit();
      expect(scene.project(const LinePoint3(0, 0, 0), size), before);
      scene.dispose();
    },
  );
  test('finite endpoints with an overflowing span are rejected', () {
    expect(
      () => LinePathData(const [
        SceneLineSegment(
          LinePoint3(-1e308, 0, 0),
          LinePoint3(1e308, 0, 0),
          Color(0xff00ff00),
        ),
      ]),
      throwsArgumentError,
    );
  });
  test('representable large spans stay finite and do not collapse', () {
    final data = LinePathData(const [
      SceneLineSegment(
        LinePoint3(0, 0, 0),
        LinePoint3(1e308, 0, 0),
        Color(0xff00ff00),
      ),
    ]);
    expect(data.scale.isFinite, isTrue);
    expect(data.scale, greaterThan(0));
    expect(data.world(const LinePoint3(0, 0, 0)).x, closeTo(-1, 1e-12));
    expect(data.world(const LinePoint3(1e308, 0, 0)).x, closeTo(1, 1e-12));
  });
  test('world conversion rejects nonrepresentable external points', () {
    final data = LinePathData(const [
      SceneLineSegment(
        LinePoint3(1e308, 0, 0),
        LinePoint3(1e308, 1, 0),
        Color(0xff00ff00),
      ),
    ]);
    expect(data.world(const LinePoint3(1e308, 0, 0)).x, 0);
    expect(() => data.world(const LinePoint3(0, 0, 0)), throwsArgumentError);
    expect(
      () => data.world(const LinePoint3(double.nan, 0, 0)),
      throwsArgumentError,
    );
  });
  test('finite Double world values that overflow GPU Float32 are rejected', () {
    final data = LinePathData(const [
      SceneLineSegment(
        LinePoint3(1e100, 0, 0),
        LinePoint3(1e100, 1, 0),
        Color(0xff00ff00),
      ),
    ]);
    expect(data.world(const LinePoint3(1e100, 0, 0)).x, 0);
    expect(() => data.world(const LinePoint3(0, 0, 0)), throwsArgumentError);
  });
}
