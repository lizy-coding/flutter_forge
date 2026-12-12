import 'package:flutter_forge_app/app/router/app_route_table.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/module_registry/module_category.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('advanced route replays stale events at mobile width', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const path = '/stream-event-replay';
    final module = AppRouteTable.modules.singleWhere(
      (entry) => entry.path == path,
    );
    expect(module.difficulty, Difficulty.advanced);
    expect(module.platformSupport.excludedPlatforms, isEmpty);
    final router = GoRouter(
      initialLocation: path,
      routes: AppRouteTable.moduleRoutesFor(
        const AppPlatformSnapshot(platform: AppTargetPlatform.web),
      ),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    final next = find.text('下一事件');
    Future<void> tap(Finder control) async {
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    Future<void> finishReplay() async {
      for (var step = 0; step < 4; step++) {
        await tap(next);
      }
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(of: next, matching: find.byType(FilledButton)),
            )
            .onPressed,
        isNull,
      );
    }

    await finishReplay();
    expect(find.text('按到达顺序更新：搜索结果 A'), findsOneWidget);
    expect(find.text('校验归属后更新：搜索结果 B'), findsOneWidget);
    expect(find.textContaining('丢弃，属于旧请求修订号'), findsOneWidget);

    await tap(find.text('从头回放'));
    expect(find.text('事件时间线 0/4'), findsOneWidget);
    await finishReplay();
    expect(find.text('校验归属后更新：搜索结果 B'), findsOneWidget);

    await tap(find.text('断线重连'));
    expect(find.text('当前连接代次：未建立'), findsOneWidget);
    expect(find.textContaining('搜索结果'), findsNothing);
    await finishReplay();
    expect(find.text('按到达顺序更新：旧连接状态：空闲'), findsOneWidget);
    expect(find.text('校验归属后更新：新连接状态：运行中'), findsOneWidget);
    expect(find.textContaining('丢弃，属于旧连接代次'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
