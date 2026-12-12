import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_forge_app/l10n/app_localizations.dart';
import 'package:flutter_forge_app/l10n/forge_localization_delegates.dart';
import 'package:flutter_forge_app/module_registry/chinese_experiment.dart';
import 'package:flutter_forge_app/module_registry/module_category.dart';
import 'package:flutter_forge_app/module_registry/module_entry.dart';
import 'package:flutter_forge_app/module_registry/module_platform_support.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_localization/forge_localization.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'idle descendant route notification defers ancestor locale update',
    (tester) async {
      final locale = LocaleController(
        supportedLocales: const [Locale('zh'), Locale('en')],
        fallbackLocale: const Locale('zh'),
        preference: 'en',
      );
      final module = ModuleEntry(
        title: 'test',
        path: '/tree-state',
        subtitle: 'test',
        category: ModuleCategory.basic,
        difficulty: Difficulty.beginner,
        concepts: const [],
        estimatedMinutes: 1,
        status: ModuleStatus.ready,
        platformSupport: const ModulePlatformSupport(),
        builder: (_) => const SizedBox.shrink(),
      );
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const _LocaleLabel()),
          GoRoute(path: '/tree-state', builder: (_, _) => const _LocaleLabel()),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        locale.dispose();
      });
      final notifyingChild = GlobalKey();
      var notifyDuringBuild = false;
      final app = LocaleScope(
        controller: locale,
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: forgeLocalizationDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          builder: (_, child) => ExperimentNavigatorLocale(
            router: router,
            modules: [module],
            child: Builder(
              key: notifyingChild,
              builder: (_) {
                if (notifyDuringBuild) {
                  notifyDuringBuild = false;
                  unawaited(
                    router.routerDelegate.setNewRoutePath(
                      router.configuration.findMatch(Uri.parse('/tree-state')),
                    ),
                  );
                }
                return child!;
              },
            ),
          ),
        ),
      );
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(find.text('locale:en'), findsOneWidget);
      // Model Router's synchronous delegate notification from a descendant
      // during an idle buildScope, as observed on native engine attachment.
      expect(tester.binding.schedulerPhase, SchedulerPhase.idle);
      notifyDuringBuild = true;
      (notifyingChild.currentContext! as Element).markNeedsBuild();
      tester.binding.buildOwner!.buildScope(tester.binding.rootElement!);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('locale:zh'), findsOneWidget);
      router.go('/');
      await tester.pumpAndSettle();
      expect(find.text('locale:en'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _LocaleLabel extends StatelessWidget {
  const _LocaleLabel();
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Text('locale:${Localizations.localeOf(context).languageCode}'),
  );
}
