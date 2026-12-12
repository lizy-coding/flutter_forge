import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('partially built line scenes roll back before failure completes', (
    tester,
  ) async {
    expect(defaultTargetPlatform, TargetPlatform.macOS);
    // Attach a host view before asynchronous IO/GPU work.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final invalidOrigin = LinePathData(const [
      SceneLineSegment(
        LinePoint3(1e308, 0, 0),
        LinePoint3(1e308, 1, 0),
        Color(0xff4ade80),
      ),
    ]);
    // Both model endpoints normalize correctly, but the grid's origin cannot.
    // This fails after real GPU line buffers and nodes have been constructed.
    final failed = LinePathSceneRuntime(invalidOrigin);
    final first = failed.initialize();
    await expectLater(first, throwsArgumentError);
    expect(failed.geometryBuilds, greaterThanOrEqualTo(2));
    expect(failed.initializationState, LinePathSceneState.failed);
    expect(failed.retainedModel, (nodes: 0, batches: 0, sceneAttached: false));
    expect(failed.rendering.ready, isFalse);
    expect(failed.rendering.metrics.lastError, contains('Normalized'));
    final builds = failed.geometryBuilds;
    expect(identical(first, failed.initialize()), isTrue);
    await expectLater(failed.initialize(), throwsArgumentError);
    expect(failed.geometryBuilds, builds);
    await tester.pumpWidget(
      MaterialApp(home: SizedBox(height: 400, child: failed.buildView())),
    );
    failed.setPosition(0, .5);
    failed.setView(LinePathView.top);
    failed.zoom(.5);
    await tester.pump(const Duration(milliseconds: 100));
    expect(failed.rendering.metrics.renderCalls, 0);
    await tester.pumpWidget(const SizedBox());
    failed.dispose();
    failed.dispose();
    expect(failed.initializationState, LinePathSceneState.disposed);
    await expectLater(failed.initialize(), throwsStateError);

    final recovered = LinePathSceneRuntime(
      LinePathData(const [
        SceneLineSegment(
          LinePoint3(0, 0, 0),
          LinePoint3(20, 10, 30),
          Color(0xff4ade80),
        ),
      ]),
    );
    await recovered.initialize();
    expect(recovered.initializationState, LinePathSceneState.ready);
    await tester.pumpWidget(
      MaterialApp(home: SizedBox(height: 400, child: recovered.buildView())),
    );
    for (
      var i = 0;
      i < 50 && recovered.rendering.metrics.renderCalls == 0;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(recovered.rendering.metrics.lastError, isNull);
    expect(recovered.rendering.metrics.renderCalls, greaterThan(0));
    recovered.setPosition(0, .5);
    await tester.pump();
    final live = recovered.retainedModel;
    final rendered = recovered.rendering.metrics.renderCalls;
    await tester.pumpWidget(const SizedBox());
    recovered.dispose();
    recovered.dispose();
    expect(recovered.retainedModel, (
      nodes: 0,
      batches: 0,
      sceneAttached: false,
    ));
    expect(recovered.rendering.isDisposed, isTrue);
    final cancelled = LinePathSceneRuntime(recovered.data);
    final pending = cancelled.initialize();
    cancelled.dispose();
    await pending;
    expect(cancelled.initializationState, LinePathSceneState.disposed);
    expect(cancelled.retainedModel, (
      nodes: 0,
      batches: 0,
      sceneAttached: false,
    ));
    expect(cancelled.geometryBuilds, 0);
    final report = {
      'scope':
          'macOS Profile, deterministic origin-normalization fault after GPU allocation; not GPU OOM or native-memory reclamation measurement',
      'failed_geometry_builds': builds,
      'failed_nodes_after_error': failed.retainedModel.nodes,
      'failed_batches_after_error': failed.retainedModel.batches,
      'failed_render_calls': failed.rendering.metrics.renderCalls,
      'fresh_instance_render_calls': rendered,
      'fresh_instance_live_nodes': live.nodes,
      'fresh_instance_disposed': recovered.rendering.isDisposed,
      'disposed_during_initialization_builds': cancelled.geometryBuilds,
    };
    binding.reportData = {'p2Rollback': report};
    final evidence = Directory(
      '${Directory.systemTemp.path}/forge-gcode-p2-evidence',
    );
    await evidence.create(recursive: true);
    await File(
      '${evidence.path}/metrics.json',
    ).writeAsString(jsonEncode(report));
    debugPrint('GCODE_P2_EVIDENCE ${evidence.path}');
    expect(tester.takeException(), isNull);
  });
}
