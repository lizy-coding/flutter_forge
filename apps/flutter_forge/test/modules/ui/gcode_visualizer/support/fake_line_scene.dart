import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';

class FakeLineScene implements LinePathScene {
  FakeLineScene(this.data, {this.pending}) {
    camera.pauseMotion();
  }
  final LinePathData data;
  final Completer<void>? pending;
  final camera = SceneCameraController();
  @override
  late final rendering = SceneRenderController(camera: camera);
  bool disposed = false;
  LinePathView? view;
  int index = -1;
  @override
  int get geometryBuilds => 1;
  @override
  Future<void> initialize() async {
    if (pending != null) await pending!.future;
  }

  @override
  Widget buildView() => const ColoredBox(color: Color(0xff111827));
  @override
  void setPosition(int segmentIndex, double fraction) {
    index = segmentIndex;
  }

  @override
  void setView(LinePathView next) {
    view = next;
  }

  @override
  void orbit(Offset delta) {}
  @override
  void pan(Offset delta) {}
  @override
  void zoom(double delta) {}
  @override
  void fit() {}
  @override
  void dispose() {
    disposed = true;
    rendering.dispose();
    camera.dispose();
  }
}
