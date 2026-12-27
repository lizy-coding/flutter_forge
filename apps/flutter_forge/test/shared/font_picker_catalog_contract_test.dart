import 'package:flutter/foundation.dart';
import 'package:flutter_forge_app/app/module_home_page.dart';
import 'package:flutter_forge_app/l10n/app_localizations.dart';
import 'package:flutter_forge_app/l10n/forge_localization_delegates.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/module_registry/module_category.dart';
import 'package:flutter_forge_app/module_registry/module_manifest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const web = AppPlatformSnapshot(platform: AppTargetPlatform.web);
  final font = moduleManifest.singleWhere(
    (module) => module.path == '/font-picker',
  );
  const labels = {
    'en':
        'Web: read-only font guide. Android/macOS/Windows: preview and import fonts.',
    'zh': 'Web：仅阅读字体回退说明；Android、macOS、Windows 可预览字体和字重、导入文件。',
  };

  test('font picker keeps a Web entry without native preview or import', () {
    expect(font.isSupportedOn(web), isTrue);
    expect(font.platformSupport.supportsFeature('font_preview', web), isFalse);
    expect(
      font.platformSupport.supportsFeature('font_file_import', web),
      isFalse,
    );
    for (final platform in [
      AppTargetPlatform.android,
      AppTargetPlatform.macOS,
      AppTargetPlatform.windows,
    ]) {
      final snapshot = AppPlatformSnapshot(platform: platform);
      expect(
        font.platformSupport.supportsFeature('font_preview', snapshot),
        isTrue,
      );
      expect(
        font.platformSupport.supportsFeature('font_file_import', snapshot),
        isTrue,
      );
    }
    expect(font.subtitle, labels['zh']);
  });

  for (final language in labels.keys) {
    testWidgets('narrow $language category card states Web limits before entry', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // Match AppRouter.create so context.push updates the Web URL.
      final previous = GoRouter.optionURLReflectsImperativeAPIs;
      addTearDown(() => GoRouter.optionURLReflectsImperativeAPIs = previous);
      GoRouter.optionURLReflectsImperativeAPIs = true;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: CategoryHomePage(
                category: ModuleCategory.ui,
                modules: [font],
                platform: web,
              ),
            ),
          ),
          GoRoute(
            path: font.path,
            builder: (context, _) => font.builder(context),
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp.router(
          locale: Locale(language),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: forgeLocalizationDelegates,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('module:/font-picker'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text(labels[language]!)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // The conditional module entry selects the actual Web implementation only
      // in a browser test; VM tests still verify both catalog locales and policy.
      if (kIsWeb) {
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/font-picker');
        expect(find.text('理解 Web 字体 fallback'), findsOneWidget);
        expect(find.byKey(const Key('load-local-font')), findsNothing);
        expect(find.byKey(const Key('open-weight-compare')), findsNothing);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
    });
  }
}
