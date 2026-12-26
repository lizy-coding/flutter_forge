import 'package:material_ui/material_ui.dart';
import 'package:flutter_forge_app/app/category_window_app.dart';
import 'package:flutter_forge_app/app/router/app_route_table.dart';
import 'package:flutter_forge_app/app/theme/app_theme_controller.dart';
import 'package:flutter_forge_app/app/theme/app_theme_selection.dart';
import 'package:flutter_forge_app/app/theme/forge_theme_tokens.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/module_registry/app_platform_scope.dart';
import 'package:flutter_forge_app/module_registry/module_category.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  const platform = AppPlatformSnapshot(platform: AppTargetPlatform.macOS);

  testWidgets(
    'a focus window changing modules in the same category releases its old router',
    (tester) async {
      final theme = AppThemeController.forTesting();
      addTearDown(theme.dispose);
      Future<GoRouter> mount(String path) async {
        final module = AppRouteTable.modules.singleWhere((m) => m.path == path);
        await tester.pumpWidget(
          CategoryWindowApp(
            category: module.category,
            module: module,
            platform: platform,
            themeController: theme,
          ),
        );
        await tester.pumpAndSettle();
        return tester
                .widget<MaterialApp>(find.byType(MaterialApp))
                .routerConfig!
            as GoRouter;
      }

      final previous = await mount('/stream-event-replay');
      final current = await mount('/observation-recovery');
      expect(
        current.routeInformationProvider.value.uri.path,
        '/observation-recovery',
      );
      expect(find.text('旧预览还能用吗？'), findsOneWidget);
      expect(
        () => previous.routeInformationProvider.addListener(() {}),
        throwsAssertionError,
      );
      expect(await mount('/observation-recovery'), same(current));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        () => current.routeInformationProvider.addListener(() {}),
        throwsAssertionError,
      );
    },
  );

  testWidgets('category window responds to shared theme changes', (
    tester,
  ) async {
    final controller = AppThemeController.forTesting(
      const AppThemeSelection(
        mode: AppThemeModePreference.dark,
        palette: AppThemePalette.graphiteForge,
      ),
    );
    await tester.pumpWidget(
      CategoryWindowApp(
        category: ModuleCategory.basic,
        platform: platform,
        themeController: controller,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      AppPlatformScope.of(tester.element(find.byType(MaterialApp))),
      same(platform),
    );
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );

    final previousRouter = tester
        .widget<MaterialApp>(find.byType(MaterialApp))
        .routerConfig;
    controller.applyRemoteSelection(
      const AppThemeSelection(
        mode: AppThemeModePreference.light,
        palette: AppThemePalette.liquidGlass,
      ).encode(),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.extension<ForgeThemeTokens>()!.glass, isTrue);
    expect(app.routerConfig, same(previousRouter));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'category window rebuild preserves the active module and router',
    (tester) async {
      await tester.pumpWidget(
        CategoryWindowApp(
          category: ModuleCategory.popupTable,
          platform: platform,
          themeController: AppThemeController.forTesting(),
        ),
      );
      await tester.pumpAndSettle();
      final router =
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
              as GoRouter;
      router.go('/popup-list-interaction/list');
      await tester.pumpAndSettle();
      expect(find.text('二维滚动表格演示'), findsOneWidget);

      await tester.pumpWidget(
        CategoryWindowApp(
          category: ModuleCategory.popupTable,
          platform: AppPlatformSnapshot(platform: platform.platform),
          themeController: AppThemeController.forTesting(),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig,
        same(router),
      );
      expect(
        router.routeInformationProvider.value.uri.path,
        '/popup-list-interaction/list',
      );
      expect(find.text('二维滚动表格演示'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        () => router.routeInformationProvider.addListener(() {}),
        throwsAssertionError,
      );
    },
  );

  testWidgets(
    'changing category replaces the router and disposes the previous one',
    (tester) async {
      await tester.pumpWidget(
        CategoryWindowApp(
          category: ModuleCategory.popupTable,
          platform: platform,
          themeController: AppThemeController.forTesting(),
        ),
      );
      await tester.pumpAndSettle();
      final previous =
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
              as GoRouter;
      previous.go('/popup-widgets');
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        CategoryWindowApp(
          category: ModuleCategory.basic,
          platform: platform,
          themeController: AppThemeController.forTesting(),
        ),
      );
      await tester.pumpAndSettle();
      final current =
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
              as GoRouter;
      expect(current, isNot(same(previous)));
      expect(current.routeInformationProvider.value.uri.path, '/');
      expect(find.text('Flutter 弹窗学习'), findsNothing);
      expect(
        () => previous.routeInformationProvider.addListener(() {}),
        throwsAssertionError,
      );
    },
  );
}
