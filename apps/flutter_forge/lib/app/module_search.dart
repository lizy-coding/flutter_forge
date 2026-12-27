import '../module_registry/chinese_experiment.dart';
import '../module_registry/concept_localizations.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import '../module_registry/module_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../module_registry/module_entry.dart';
import 'navigation_session.dart';

// Normalize the matching key only. Keep the actual IME text for restoration.
String _searchKey(String text) => text
    .replaceAllMapped(
      RegExp(r'[！-～]'),
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
    )
    .toLowerCase()
    .replaceAllMapped(
      RegExp(r"([a-z0-9])['’‐‑–—-](?=[a-z0-9])"),
      (match) => match[1]!,
    );

bool matchesModule(ModuleEntry module, String query) => _searchKey(
  [
    module.title,
    module.subtitle,
    module.category.label,
    ...module.concepts,
    module.category.labelIn(lookupAppLocalizations(const Locale('en'))),
    ...module.concepts.map(
      (value) =>
          localizedConcept(value, lookupAppLocalizations(const Locale('en'))),
    ),
    localizedModuleTitle(module, lookupAppLocalizations(const Locale('en'))),
    localizedModuleSubtitle(module, lookupAppLocalizations(const Locale('en'))),
  ].join(' '),
).contains(_searchKey(query.trim()));

Future<void> showModuleSearch(
  BuildContext context,
  List<ModuleEntry> modules,
) async {
  final session = NavigationSessionScope.maybeOf(context);
  final revision = session?.searchRevision;
  while (true) {
    if (!context.mounted) return;
    final selected = await showSearch<String?>(
      context: context,
      query: session?.searchQuery ?? '',
      delegate: ModuleSearchDelegate(
        modules,
        session: session,
        searchLabel: frameworkStrings(context).searchHint,
      ),
    );
    if (selected == null || !context.mounted) return;
    await context.push(selected);
    if (session?.searchRevision != revision) return;
  }
}

class ModuleSearchDelegate extends SearchDelegate<String?> {
  ModuleSearchDelegate(
    this.modules, {
    this.session,
    this.searchLabel = '搜索模块、概念或分类',
  });

  final String searchLabel;
  final List<ModuleEntry> modules;
  final NavigationSession? session;

  @override
  String get searchFieldLabel => searchLabel;

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(
        tooltip: frameworkStrings(context).clearSearch,
        onPressed: () => query = '',
        icon: const Icon(Icons.clear),
      ),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    tooltip: frameworkStrings(context).back,
    onPressed: () => close(context, null),
    icon: const Icon(Icons.arrow_back),
  );

  @override
  Widget buildResults(BuildContext context) => _results(context);

  @override
  Widget buildSuggestions(BuildContext context) => _results(context);

  Widget _results(BuildContext context) =>
      frameworkLanguage(context, Builder(builder: _localizedResults));

  Widget _localizedResults(BuildContext context) {
    final normalized = query.trim().toLowerCase();
    session?.searchQuery = query;
    final matches = normalized.isEmpty
        ? const <ModuleEntry>[]
        : modules
              .where((module) => matchesModule(module, normalized))
              .toList(growable: false);
    if (normalized.isNotEmpty && matches.isEmpty) {
      return Center(
        child: TextButton(
          onPressed: () => query = '',
          child: Text(frameworkStrings(context).noResults),
        ),
      );
    }
    final results = ListView.builder(
      key: PageStorageKey('module-search:$normalized'),
      itemCount: matches.length,
      itemBuilder: (context, index) {
        final module = matches[index];
        return ListTile(
          title: Text(module.titleFor(context)),
          subtitle: Text(
            '${module.category.labelFor(context)} · ${frameworkStrings(context).chineseExperiment}',
          ),
          onTap: () {
            close(context, module.path);
          },
        );
      },
    );
    return session == null
        ? results
        : PageStorage(bucket: session!.pages, child: results);
  }
}
