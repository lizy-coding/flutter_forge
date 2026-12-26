import 'package:flutter_forge_app/app/app.dart';
import 'package:flutter_forge_app/app/app_platform_provider.dart';
import 'package:flutter_forge_app/app/workbench_history.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/shared/platform/build_features.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_localization/forge_localization.dart';
import 'package:material_ui/material_ui.dart';

import '../support/automation/app_fixture.dart';

const android = AppPlatformSnapshot(platform: AppTargetPlatform.android);
Finder keyed(String key) => find.byKey(ValueKey(key));

void portrait(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 680);
  addTearDown(tester.view.reset);
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Android category, module, rotation and switching retain a home route',
    (tester) async {
      portrait(tester);
      await withApp(tester, android, (app) async {
        await tap(tester, keyed('learning-category:basic'));
        await tap(tester, keyed('module:/tree-state'));
        expect(app.location, '/tree-state');
        await back(tester);
        expect(app.location, '/category/basic');
        tester.view.physicalSize = const Size(720, 320);
        await tester.pumpAndSettle();
        await tap(
          tester,
          find
              .descendant(
                of: find.byType(NavigationRail),
                matching: find.byIcon(Icons.bolt_outlined),
              )
              .first,
        );
        expect(app.location, '/category/async');
        tester.view.physicalSize = const Size(320, 680);
        await tester.pumpAndSettle();
        await back(tester);
        expect(app.location, '/');
        expect(app.history.recent, contains('/tree-state'));
        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets(
    'Android drawer starts a category and switching from a module replaces the old category',
    (tester) async {
      portrait(tester);
      await withApp(tester, android, (app) async {
        await tap(tester, find.byIcon(Icons.menu));
        await tap(tester, keyed('category-drawer:basic'));
        expect(find.byType(NavigationDrawer), findsNothing);
        await tap(tester, keyed('module:/tree-state'));
        tester.view.physicalSize = const Size(720, 320);
        await tester.pumpAndSettle();
        await tap(
          tester,
          find
              .descendant(
                of: find.byType(NavigationRail),
                matching: find.byIcon(Icons.bolt_outlined),
              )
              .first,
        );
        expect(app.location, '/category/async');
        await back(tester);
        expect(app.location, '/');
      });
    },
  );

  testWidgets(
    'Android rail switch dismisses search continuation but keeps its query',
    (tester) async {
      portrait(tester);
      await withApp(tester, android, (app) async {
        await tap(tester, keyed('learning-home-search'));
        await tester.enterText(find.byType(TextField).last, 'RenderObject');
        await tester.pumpAndSettle();
        await tap(tester, find.text('三棵树与生命周期'));
        tester.view.physicalSize = const Size(720, 320);
        await tester.pumpAndSettle();
        await tap(
          tester,
          find
              .descendant(
                of: find.byType(NavigationRail),
                matching: find.byIcon(Icons.bolt_outlined),
              )
              .first,
        );
        expect(keyed('category-page:async'), findsOneWidget);
        expect(find.text('RenderObject'), findsNothing);
        await back(tester);
        expect(app.location, '/');
        await tap(tester, keyed('learning-home-search'));
        expect(find.text('RenderObject'), findsOneWidget);
      });
    },
  );

  testWidgets(
    'Android IME search clears a miss and restores the query across locale and rotation',
    (tester) async {
      portrait(tester);
      final app = AppFixture(android);
      final locale = LocaleController(
        supportedLocales: const [Locale('zh'), Locale('en')],
        fallbackLocale: const Locale('zh'),
        systemLocales: const [Locale('en')],
      );
      try {
        await tester.pumpWidget(
          LocaleScope(
            controller: locale,
            child: WorkbenchHistoryScope(
              history: app.history,
              child: ProviderScope(
                overrides: [appPlatformProvider.overrideWithValue(android)],
                child: App(router: app.router, themeController: app.theme),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, keyed('learning-home-search'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 256);
        final field = find.byType(TextField).last;
        await tester.enterText(field, 'no-such-topic');
        await tester.pumpAndSettle();
        await tap(tester, find.text('No matching modules. Clear search'));
        await tester.enterText(field, 'RenderObject');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tap(tester, find.text('Three trees and lifecycle'));
        expect(app.location, '/tree-state');
        tester.view.physicalSize = const Size(720, 320);
        await locale.setPreference('zh');
        await tester.pumpAndSettle();
        await back(tester);
        expect(find.text('RenderObject'), findsOneWidget);
        expect(find.text('三棵树与生命周期'), findsOneWidget);
        await back(tester);
        expect(keyed('learning-home'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await app.close(tester);
        locale.dispose();
      }
    },
  );

  testWidgets(
    'Android recommendation retries after an unknown input and survives module return',
    (tester) async {
      portrait(tester);
      await withApp(tester, android, (app) async {
        final input = keyed('discovery-question');
        await tester.scrollUntilVisible(
          input,
          250,
          scrollable: find
              .descendant(
                of: keyed('learning-home'),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        for (final question in ['unknown', '宽度与布局']) {
          await tester.enterText(input, question);
          final submit = keyed('discovery-submit');
          await tester.ensureVisible(submit);
          await tester.pumpAndSettle();
          final send =
              tester.widget<FilledButton>(submit.hitTestable()).onPressed!
                  as Future<void> Function();
          await tester.runAsync(send);
          await tester.pumpAndSettle();
          if (question == 'unknown') {
            expect(find.textContaining('回放仅覆盖'), findsOneWidget);
          }
        }
        expect(find.textContaining('回放仅覆盖'), findsNothing);
        await tap(tester, find.byTooltip('进入模块').first);
        expect(app.location, '/constraint-layout');
        await back(tester);
        expect(app.location, '/');
        expect(find.text('宽度与布局'), findsOneWidget);
        expect(find.byTooltip('进入模块'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    },
    skip: offlineEdition,
  );
}
