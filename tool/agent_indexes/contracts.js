const { platformContract } = require('./availability');
const fs = require('fs');
const path = require('path');

const machineContracts = {
  no_natural_language: true,
  doc_consumer: 'coding_agent',
  doc_mode: 'machine_contract',
};

function moduleContract(declaration, entrypoints, contracts = machineContracts) {
  const { category, id, route, status, depends, owns = ['module_entry', 'module_ui', 'module_docs'], validation = ['flutter analyze'] } = declaration;
  return {
    schema: 'vibecoding.harness.ai_analysis.v2',
    mode: 'module_contract',
    node: {
      id: `flutter_forge_app.modules.${category}.${id}`,
      kind: 'learning_module',
      package: 'flutter_forge_app',
      path: `lib/modules/${category}/${id}`,
      status,
    },
    route,
    category,
    platform_support: platformContract(declaration),
    entrypoints: entrypoints.length ? entrypoints : ['module_entry.dart'],
    owns,
    depends,
    children: [],
    analysis_parent: `lib/modules/${category}/AI_ANALYSIS.md`,
    contracts,
    validation,
  };
}

function writeContracts({ appRoot, modules, workspacePackages, categoryMeta, contracts, facts, writeJson }) {
  function nodePath(rel) {
    return rel.replace(/\/?AI_ANALYSIS\.md$/, '') || '.';
  }
  function writeIndex({
    rel,
    id,
    kind,
    status = 'active',
    entrypoints = [],
    owns = [],
    depends = [],
    children = [],
    validation = ['flutter analyze'],
  }) {
    writeJson(rel, {
      schema: 'vibecoding.harness.ai_analysis.v2',
      mode: 'index',
      node: {
        id,
        kind,
        package: 'flutter_forge_app',
        path: nodePath(rel),
        status,
      },
      entrypoints,
      owns,
      depends,
      children,
      contracts,
      validation,
    });
  }

  function writeSchema() {
    writeJson('AI_ANALYSIS_SCHEMA.json', {
      schema: 'flutter_forge.agent_docs.schema.v2',
      syntax: 'json_config',
      prose: 'forbidden',
      markdown: 'forbidden',
      generated_by: 'tool/generate_agent_indexes.js',
      documents: {
        project_context: 'AI_PROJECT_CONTEXT.md',
        refactor_plan: 'REFACTOR_PLAN.md',
        module_index: 'lib/AI_MODULE_INDEX.md',
        analysis_glob: '**/AI_ANALYSIS.md',
      },
      levels: {
        workspace: ['AI_ANALYSIS.md'],
        package_contract: workspacePackages.map(({ path: packagePath }) => `${packagePath}/AI_ANALYSIS.md`),
        section: [
          'lib/AI_ANALYSIS.md',
          'lib/app/AI_ANALYSIS.md',
          'lib/module_registry/AI_ANALYSIS.md',
          'lib/shared/AI_ANALYSIS.md',
          'lib/modules/AI_ANALYSIS.md',
        ],
        subsection: [
          'lib/app/router/AI_ANALYSIS.md',
          'lib/shared/platform/AI_ANALYSIS.md',
          'lib/shared/multi_window/AI_ANALYSIS.md',
          'lib/shared/popup/AI_ANALYSIS.md',
          'lib/shared/table/AI_ANALYSIS.md',
          'lib/shared/workflows/AI_ANALYSIS.md',
          'lib/shared/genui/AI_ANALYSIS.md',
          'lib/modules/basic/AI_ANALYSIS.md',
          'lib/modules/async/AI_ANALYSIS.md',
          'lib/modules/state/AI_ANALYSIS.md',
          'lib/modules/ui/AI_ANALYSIS.md',
          'lib/modules/popup_table/AI_ANALYSIS.md',
          'lib/modules/platform/AI_ANALYSIS.md',
        ],
        module_contract: ['lib/modules/*/*/AI_ANALYSIS.md'],
      },
      required_keys: ['schema', 'mode', 'node', 'entrypoints', 'owns', 'depends', 'children', 'contracts', 'validation'],
      node_required_keys: ['id', 'kind', 'package', 'path', 'status'],
      contracts_required: {
        no_natural_language: true,
        doc_consumer: 'coding_agent',
        doc_mode: 'machine_contract',
      },
      module_contract_policy: {
        keep_for_module_rule: true,
        content: ['route', 'category', 'status', 'platform_support', 'entrypoints', 'analysis_parent'],
        avoid: ['class_descriptions', 'long_file_inventory', 'natural_language_notes'],
      },
      package_contract_policy: {
        required_for_workspace_member: true,
        content: ['package_type', 'workspace', 'entrypoints', 'owns', 'depends', 'validation', 'test_status'],
        avoid: ['platform_claims_not_proven_by_manifest', 'natural_language_notes'],
      },
    });
  }

  function writeModuleIndex() {
    writeJson('lib/AI_MODULE_INDEX.md', {
      schema: 'flutter_forge.agent_docs.module_index.v1',
      registry: 'lib/module_registry/module_manifest.dart',
      count: modules.length,
      modules: modules.map((module) => {
        const { category, id, route, status, depends } = module;
        return ({
        id,
        category,
        path: `lib/modules/${category}/${id}`,
        route,
        status,
        depends,
        platform_support: platformContract(module),
        analysis: `lib/modules/${category}/${id}/AI_ANALYSIS.md`,
      }); }),
    });
  }

  function writeRootIndexes() {
    writeIndex({
      rel: 'AI_ANALYSIS.md',
      id: 'flutter_forge.root',
      kind: 'workspace_index',
      entrypoints: ['lib/main.dart', 'lib/app/app_bootstrap.dart', 'lib/app/app.dart', 'lib/app/router/app_route_table.dart'],
      owns: ['app_shell', 'module_registry', 'shared_capabilities', 'learning_modules', 'host_integrations'],
      depends: [
        `git:${facts.gcodeDependency.url}#${facts.gcodeDependency.ref}`,
        'lib/shared/learning',
        ...workspacePackages.map(({ path: packagePath }) => packagePath),
      ],
      children: [
        'lib/AI_ANALYSIS.md',
        'lib/app/AI_ANALYSIS.md',
        'lib/module_registry/AI_ANALYSIS.md',
        'lib/shared/AI_ANALYSIS.md',
        'lib/modules/AI_ANALYSIS.md',
        ...workspacePackages.map(({ path: packagePath }) => `${packagePath}/AI_ANALYSIS.md`),
      ],
      validation: ['node --test tool/agent_indexes/generator.test.js', 'node tool/generate_agent_indexes.js --check', 'bash tool/generate_harness_ai_analysis.sh', 'dart format --output=none --set-exit-if-changed .', 'flutter analyze', 'bash tool/quality_gate.sh'],
    });
    writeIndex({
      rel: 'lib/AI_ANALYSIS.md',
      id: 'flutter_forge_app.lib',
      kind: 'source_index',
      entrypoints: ['main.dart', 'app/app_bootstrap.dart', 'app/app.dart', 'app/router/app_route_table.dart'],
      owns: ['app', 'module_registry', 'shared', 'modules'],
      depends: ['flutter_sdk', 'go_router', 'flutter_riverpod'],
      children: ['app/AI_ANALYSIS.md', 'module_registry/AI_ANALYSIS.md', 'shared/AI_ANALYSIS.md', 'modules/AI_ANALYSIS.md'],
    });
  }

  function writeLayerIndexes() {
    writeIndex({
      rel: 'lib/app/AI_ANALYSIS.md',
      id: 'flutter_forge_app.app',
      kind: 'app_index',
      entrypoints: ['app.dart', 'app_bootstrap.dart', 'app_platform_provider.dart', 'adaptive_app_shell.dart', 'forge_bubble_navigation.dart', 'desktop_window_host.dart', 'desktop_workbench_shell.dart', 'module_quick_open.dart', 'module_discovery_panel.dart', 'module_discovery_surface.dart', 'module_discovery_session.dart', 'module_discovery_replay.dart', 'workbench_history.dart', 'workbench_home_page.dart', 'learning_home_page.dart', 'navigation_session.dart', 'module_search.dart', 'creator_home_page.dart', 'creator_profile.dart', 'offline_privacy.dart', 'android_privacy_consent.dart', 'full_privacy.dart', 'privacy_data_panel.dart', 'privacy_policy_data.dart', 'module_home_page.dart', 'unsupported_module_page.dart', 'navigation_policy.dart', 'category_window_app.dart', 'theme/app_theme.dart', 'theme/app_theme_selection.dart', 'theme/app_theme_controller.dart', 'theme/forge_theme_tokens.dart', 'theme/forge_glass.dart', 'theme/theme_mode_button.dart', 'router/app_router.dart', 'router/app_route_table.dart'],
      owns: ['host_bootstrap', 'android_startup_privacy_consent', 'platform_snapshot_injection', 'material_app_router', 'router', 'web_mobile_learning_home', 'desktop_workbench_home', 'creator_about', 'module_catalog', 'shared_module_metadata_search', 'session_navigation_positions', 'native_window_material', 'unsupported_module_route', 'responsive_navigation_shell', 'adaptive_category_navigation', 'desktop_module_focus_window_shell', 'focus_window_router_lifecycle', 'main_window_focus_management', 'light_dark_theme', 'theme_palette_catalog', 'theme_semantic_tokens', 'theme_preference_persistence', 'cross_window_theme_sync', 'shared_desktop_window_commands', 'platform_titlebar_and_client_toolbar', 'native_fullscreen_toggle', 'titlebar_home_navigation', 'two_level_module_navigation', 'recent_module_history', 'desktop_quick_open', 'generated_module_discovery', 'discovery_progressive_apply', 'discovery_local_filter', 'discovery_offline_replay'],
      depends: ['go_router', 'flutter_riverpod', 'url_launcher', 'liquid_glass_easy', 'module_registry', 'shared/multi_window', 'shared/genui', 'genui', 'a2ui_core', 'json_schema_builder', 'dio', 'modules'],
      children: ['router/AI_ANALYSIS.md'],
    });
    writeIndex({
      rel: 'lib/app/router/AI_ANALYSIS.md',
      id: 'flutter_forge_app.app.router',
      kind: 'router_index',
      entrypoints: ['app_router.dart', 'app_route_table.dart'],
      owns: ['go_router_root', 'adaptive_shell_route', 'workbench_home_route', 'web_mobile_learning_home_route', 'creator_about_route', 'category_route', 'stable_guarded_module_routes', 'module_route_aggregation', 'module_catalog_composition'],
      depends: ['app/adaptive_app_shell', 'app/creator_home_page', 'app/workbench_home_page', 'app/learning_home_page', 'app/module_home_page', 'module_registry', 'modules'],
    });
    writeIndex({
      rel: 'lib/module_registry/AI_ANALYSIS.md',
      id: 'flutter_forge_app.module_registry',
      kind: 'registry_index',
      entrypoints: ['app_platform_snapshot.dart', 'app_platform_scope.dart', 'module_entry.dart', 'module_category.dart', 'module_platform_support.dart', 'module_platform_policies.dart', 'module_catalog_utils.dart', 'chinese_experiment.dart', 'module_localizations.dart', 'concept_localizations.dart'],
      owns: ['platform_snapshot', 'platform_snapshot_scope', 'product_target_platforms', 'module_entry_model', 'module_category_enum', 'difficulty_enum', 'module_status_enum', 'excluded_platform_availability', 'capability_derived_feature_policy', 'module_catalog_filtering', 'category_route_rebasing', 'shared_guarded_route_composition', 'child_route_semantics'],
      depends: ['flutter_material', 'go_router', 'flutter_localizations', 'intl', 'forge_localization', 'l10n'],
    });
    writeIndex({
      rel: 'lib/shared/AI_ANALYSIS.md',
      id: 'flutter_forge_app.shared',
      kind: 'shared_index',
      entrypoints: ['learning', 'multi_window', 'platform', 'popup', 'table', 'workflows'],
      owns: ['business_free_capabilities', 'learning_templates', 'desktop_window_lifecycle', 'platform_boundaries', 'popup_ownership', 'reusable_table_view', 'workflow_control_transport'],
      depends: ['desktop_multi_window', 'packages/file_picker_bridge', 'packages/forge_agent_core', 'dio'],
      children: ['multi_window/AI_ANALYSIS.md', 'platform/AI_ANALYSIS.md', 'popup/AI_ANALYSIS.md', 'table/AI_ANALYSIS.md', 'workflows/AI_ANALYSIS.md', 'genui/AI_ANALYSIS.md'],
    });
    writeIndex({
      rel: 'lib/shared/popup/AI_ANALYSIS.md',
      id: 'flutter_forge_app.shared.popup',
      kind: 'shared_capability_index',
      entrypoints: ['popup_scope.dart'],
      owns: ['owned_popup_routes', 'overlay_group_lifecycle', 'cancellable_sequences'],
      depends: ['flutter_material'],
      validation: ['flutter analyze', 'flutter test test/shared/popup'],
    });
    writeIndex({
      rel: 'lib/shared/table/AI_ANALYSIS.md',
      id: 'flutter_forge_app.shared.table',
      kind: 'shared_capability_index',
      entrypoints: ['scroll_table.dart'],
      owns: ['two_dimensional_table_view', 'pinned_headers', 'cell_interaction_callbacks'],
      depends: ['flutter_material', 'two_dimensional_scrollables'],
      validation: ['flutter analyze', 'flutter test test/modules/popup_table'],
    });
    writeIndex({
      rel: 'lib/shared/genui/AI_ANALYSIS.md',
      id: 'flutter_forge_app.shared.genui',
      kind: 'shared_capability_index',
      entrypoints: ['model_source.dart', 'model_connection_dialog.dart', 'session_core.dart'],
      owns: ['bounded_model_transport', 'model_connection_form_with_remembered_endpoint', 'ephemeral_access_token', 'a2ui_session_run_state_machine'],
      depends: ['dio', 'flutter_material', 'genui', 'a2ui_core', 'shared_preferences'],
      validation: ['flutter analyze', 'flutter test test/shared/genui_session_core_test.dart test/shared/model_connection_dialog_test.dart'],
    });
    writeIndex({
      rel: 'lib/shared/workflows/AI_ANALYSIS.md',
      id: 'flutter_forge_app.shared.workflows', kind: 'shared_capability_index',
      entrypoints: ['hub_client.dart'],
      owns: ['workflow_hub_http_transport', 'ephemeral_connection_auth'], depends: ['dio'],
      validation: ['flutter analyze', 'flutter test test/modules/ui/workflow_workbench'],
    });
    writeIndex({
      rel: 'lib/shared/multi_window/AI_ANALYSIS.md',
      id: 'flutter_forge_app.shared.multi_window',
      kind: 'shared_capability_index',
      entrypoints: ['multi_window_manager.dart', 'mac_window.dart'],
      owns: ['desktop_window_lifecycle', 'desktop_window_arguments', 'window_backend_protocol'],
      depends: ['desktop_multi_window', 'module_registry'],
    });
    writeIndex({
      rel: 'lib/shared/platform/AI_ANALYSIS.md',
      id: 'flutter_forge_app.shared.platform',
      kind: 'shared_boundary_index',
      status: 'transition',
      entrypoints: ['build_features.dart'],
      owns: ['platform_boundary', 'host_channel_registry', 'compile_time_offline_distribution_policy'],
      depends: ['packages/file_picker_bridge', 'macos/Runner/AppDelegate.swift'],
      validation: ['flutter analyze', 'flutter build macos'],
    });
  }

  function writeModuleIndexes() {
    writeIndex({
      rel: 'lib/modules/AI_ANALYSIS.md',
      id: 'flutter_forge_app.modules',
      kind: 'modules_index',
      entrypoints: ['basic', 'async', 'state', 'ui', 'popup_table', 'platform'],
      owns: ['learning_module_categories', 'route_registered_modules'],
      depends: ['module_registry', 'shared_learning'],
      children: ['basic/AI_ANALYSIS.md', 'async/AI_ANALYSIS.md', 'state/AI_ANALYSIS.md', 'ui/AI_ANALYSIS.md', 'popup_table/AI_ANALYSIS.md', 'platform/AI_ANALYSIS.md'],
    });
    for (const [category, [children, owns, depends]] of Object.entries(categoryMeta)) {
      writeIndex({
        rel: `lib/modules/${category}/AI_ANALYSIS.md`,
        id: `flutter_forge_app.modules.${category}`,
        kind: 'module_category_index',
        entrypoints: children,
        owns,
        depends,
        children: children.map((module) => `${module}/AI_ANALYSIS.md`),
      });
    }
  }

  function writeModuleContracts() {
    for (const declaration of modules) {
      const { category, id: module } = declaration;
      const dir = path.join(appRoot, 'lib/modules', category, module);
      const entrypoints = [];
      for (const item of ['module_entry.dart', 'module_root.dart', 'module_routes.dart']) {
        if (fs.existsSync(path.join(dir, item))) entrypoints.push(item);
      }
      for (const item of ['pages', 'widgets', 'state']) {
        if (fs.existsSync(path.join(dir, item))) entrypoints.push(item);
      }
      writeJson(`lib/modules/${category}/${module}/AI_ANALYSIS.md`, moduleContract(declaration, entrypoints, contracts));
    }
  }

  function writePackageContracts() {
    for (const packageMeta of workspacePackages) {
      writeJson(`${packageMeta.path}/AI_ANALYSIS.md`, {
        schema: 'vibecoding.harness.ai_analysis.v2',
        mode: 'package_contract',
        node: {
          id: `flutter_forge.workspace.${packageMeta.name}`,
          kind: packageMeta.kind,
          package: packageMeta.name,
          path: packageMeta.path,
          status: 'active',
        },
        package_type: packageMeta.kind,
        workspace: {
          member: true,
          resolution: 'workspace',
          resolution_status: 'active',
          resolution_blocker: 'none',
        },
        entrypoints: packageMeta.entrypoints,
        owns: packageMeta.owns,
        depends: packageMeta.depends,
        children: [],
        contracts,
        validation: packageMeta.validation,
        test_status: packageMeta.test_status,
      });
    }
  }
  writeSchema();
  writeModuleIndex();
  writeRootIndexes();
  writeLayerIndexes();
  writeModuleIndexes();
  writeModuleContracts();
  writePackageContracts();
}
module.exports = { machineContracts, moduleContract, writeContracts };
