import 'package:flutter_forge_app/app/router/app_route_table.dart';
import 'package:flutter_forge_app/app/unsupported_module_page.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/modules/async/stream_event_replay/replay_session.dart';
import 'package:flutter_forge_app/modules/ui/genui_workbench/genui_session.dart';
import 'package:flutter_forge_app/shared/learning/observation_review.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Web guard never substitutes a main-isolate benchmark for the worker',
    (tester) async {
      const web = AppPlatformSnapshot(platform: AppTargetPlatform.web);
      final router = GoRouter(
        initialLocation: '/isolate-basic',
        routes: AppRouteTable.moduleRoutesFor(web),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(find.byType(UnsupportedModulePage), findsOneWidget);
      expect(find.text('运行对照'), findsNothing);
    },
  );

  testWidgets('review steps are read-only even after the stream has finished', (
    tester,
  ) async {
    final session = ReplaySession();
    addTearDown(session.close);
    for (var i = 0; i < 4; i++) {
      session.dispatch(ExperimentAction(session.target, 'step'));
    }
    final key = session.target;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ObservationReview(port: session)),
        ),
      ),
    );
    for (final label in ['观测回看 · 4/4', '设为参照', '上一步']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('到达 搜索结果 A'), findsOneWidget);
    expect(find.textContaining('到达 搜索结果 B'), findsOneWidget);
    expect(find.textContaining('有效结果 搜索结果 B'), findsNWidgets(2));
    expect(session.target, key);
    expect(session.timeline, hasLength(4));
  });

  test(
    'GenUI history records observed frames, never predictions or stale frames',
    () async {
      final session = GenuiSession();
      addTearDown(session.dispose);
      final port = session.attachPort();
      await session.submit('松约束');
      final initial = session.revision;
      expect(port.samples, isEmpty);
      session.observe(initial, 120, 60);
      session.updateParameter('tight', true);
      session.observe(initial, 99, 60);
      expect(port.samples, hasLength(1));
      session.observe(session.revision, 240, 60);
      expect(port.sampleSummary(port.samples.first), contains('松 · 父宽 240'));
      expect(port.sampleSummary(port.samples.last), contains('紧 · 父宽 240'));
      expect(port.samples.first.observation!.values['actualWidth'], 120);
      session.reset();
      expect(port.samples, isEmpty);
    },
  );
}
