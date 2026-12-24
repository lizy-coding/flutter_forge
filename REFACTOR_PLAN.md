{
  "schema": "flutter_forge.agent_docs.refactor_plan.v1",
  "objective": "configuration_truth_and_generator_maintainability",
  "active_phase": "configuration_convergence",
  "evidence_semantics": "historical_records_not_current_revision_acceptance",
  "maintenance_standard": "support_declarations_and_known_runtime_constraints",
  "verification_tracking": "not_part_of_daily_maintenance",
  "completed_milestones": [
    "directory_layers",
    "shared_package_extraction",
    "module_manifest_route_composition",
    "module_analysis_coverage",
    "app_navigation_boundary",
    "host_bootstrap_boundary",
    "workspace_package_import",
    "agent_takeover_ready",
    "pc_window_lifecycle_baseline",
    "pc_build_matrix",
    "flutter_scene_3d_macos_baseline",
    "platform_snapshot_guarded_routes"
  ],
  "dependency_migration": {
    "layout": "pub_workspace",
    "internal_packages": [
      "packages/forge_agent_core",
      "packages/forge_app_info",
      "packages/forge_localization",
      "packages/bluetooth_system_bridge",
      "packages/flutter_biometric",
      "packages/forge_articles",
      "packages/forge_scene_viewer",
      "packages/usb_network_bridge",
      "packages/usb_detector_bridge",
      "packages/forge_notification_bridge",
      "packages/flutter_battery",
      "packages/file_picker_bridge",
      "packages/flutter_ioc_core",
      "packages/desktop_multi_window"
    ],
    "workspace_resolution_status": "active",
    "workspace_resolution_blocker": "none"
  },
  "work_queue": [
    {
      "id": "windows_standard_system_frame",
      "priority": 24,
      "status": "pending",
      "implementation_status": "implemented_simulated_widget_verified_windows_build_and_host_pending",
      "decision": "docs/adr/0021-windows-standard-system-frame.md",
      "targets": [
        "apps/flutter_forge/windows/runner/desktop_window_host.cpp",
        "apps/flutter_forge/lib/app/desktop_workbench_shell.dart",
        "apps/flutter_forge/lib/app/desktop_window_host.dart"
      ],
      "acceptance": [
        "windows_build",
        "main_and_category_system_caption_controls",
        "native_resize_snap_and_dpi",
        "fullscreen_restore_and_focus",
        "client_toolbar_navigation_and_search"
      ]
    },
    {
      "id": "desktop_native_material_compatibility",
      "priority": 22,
      "status": "pending",
      "implementation_status": "implemented_macos_integration_pass_windows_host_pending",
      "decision": "docs/adr/0018-platform-interaction-and-native-materials.md",
      "targets": [
        "apps/flutter_forge/lib/app",
        "apps/flutter_forge/macos/Runner",
        "apps/flutter_forge/windows/runner",
        "packages/desktop_multi_window"
      ],
      "acceptance": [
        "evaluate_flutter_acrylic_without_transferring_window_control_ownership",
        "per_engine_main_and_category_window_material_binding",
        "macos_native_material_and_windows_standard_frame_solid_compatibility",
        "system_transparency_high_contrast_and_saved_preference_fallback",
        "independent_host_build_and_window_interaction_checks"
      ]
    },
    {
      "id": "four_platform_interaction_rules",
      "priority": 23,
      "status": "pending",
      "implementation_status": "implemented_platform_validation_partial",
      "decision": "docs/adr/0018-platform-interaction-and-native-materials.md",
      "depends_on": [
        "desktop_native_material_compatibility"
      ],
      "targets": [
        "apps/flutter_forge/lib/app",
        "apps/flutter_forge/test/shared",
        "tool/agent_indexes/routes.js"
      ],
      "acceptance": [
        "semantic_basic_page_material_and_solid_teaching_surfaces",
        "web_mobile_search_categories_recent_home_and_about",
        "shared_title_subtitle_category_concepts_search",
        "session_query_category_scroll_return_and_browser_history",
        "preserved_saved_preferences_and_module_entry_history",
        "shared_teaching_content_and_blocking_overflow_repairs",
        "quality_gate_and_separate_platform_interaction_checks"
      ]
    },
    {
      "id": "module_platform_contract",
      "priority": 1,
      "status": "completed",
      "changes": [
        "ModuleEntry.platform_support",
        "ModuleHomePage.availability_state"
      ],
      "acceptance": [
        "catalog_platform_metadata_complete",
        "unsupported_module_state_visible"
      ]
    },
    {
      "id": "responsive_navigation_policy",
      "priority": 2,
      "status": "completed",
      "changes": [
        "NavigationPolicy",
        "CategoryNavigation.mobile_in_app_mode"
      ],
      "acceptance": [
        "android_ios_web_in_app_navigation",
        "compact_width_in_app_navigation",
        "desktop_large_window_policy_test"
      ]
    },
    {
      "id": "platform_plugin_audit",
      "priority": 5,
      "status": "completed",
      "targets": [
        "desktop_multi_window",
        "file_picker_bridge",
        "usb_android_method_channel",
        "device_info_plus"
      ],
      "acceptance": [
        "android_support_matrix",
        "unsupported_fallbacks",
        "android_file_selector_mapping"
      ],
      "evidence": [
        "desktop_multi_window is gated out of Android navigation",
        "file_picker_bridge selects file_selector on Android",
        "usb_detector uses the Android usb_detector/usb MethodChannel",
        "device_info_plus is registered in GeneratedPluginRegistrant.java"
      ]
    },
    {
      "id": "usb_platform_boundary",
      "priority": 6,
      "status": "pending",
      "targets": [
        "lib/modules/platform/usb_detector"
      ],
      "acceptance": [
        "no_windows_hardcode",
        "android_system_info",
        "error_branch_test",
        "mobile_usb_route_disabled"
      ],
      "evidence": [
        "USB module remains catalog-visible but has no supported host routes",
        "generic Android USB monitoring is deferred until a concrete OTG workflow exists"
      ]
    },
    {
      "id": "mobile_layout_baseline",
      "priority": 7,
      "status": "pending",
      "viewport_width_dp": 360,
      "targets": [
        "module_home",
        "category_home",
        "ready_modules",
        "recommended_modules"
      ],
      "acceptance": [
        "no_overflow",
        "safe_area",
        "keyboard_avoidance",
        "touch_targets"
      ]
    },
    {
      "id": "android_host",
      "priority": 8,
      "status": "completed",
      "depends_on": [
        "module_platform_contract",
        "platform_plugin_audit"
      ],
      "acceptance": [
        "android_directory",
        "manifest_capabilities",
        "debug_apk",
        "emulator_smoke",
        "single_window_navigation"
      ],
      "evidence": [
        "Android host directory and USB host manifest feature exist",
        "debug APK builds and installs on API 35 emulator",
        "MainActivity reaches Fully drawn with a live process and no fatal log",
        "singleTop Activity and in-app NavigationPolicy keep Android single-window behavior"
      ]
    },
    {
      "id": "android_compatibility_plan",
      "priority": 9,
      "status": "planned",
      "depends_on": [
        "platform_plugin_audit",
        "usb_platform_boundary",
        "mobile_layout_baseline",
        "android_host"
      ],
      "phases": [
        "android_host_and_manifest",
        "platform_capability_fallbacks",
        "mobile_navigation_and_layout",
        "module_matrix_and_unavailable_states",
        "emulator_smoke_and_release_candidate"
      ],
      "acceptance": [
        "flutter_build_apk_debug",
        "android_emulator_smoke",
        "single_window_in_app_navigation",
        "unsupported_capability_state_visible",
        "no_android_analyzer_or_test_regressions"
      ]
    },
    {
      "id": "web_compatibility_boundary",
      "priority": 12,
      "status": "completed",
      "targets": [
        "lib/modules/async/isolate_basic",
        "lib/modules/async/isolate_task_manager",
        "lib/modules/platform/dio_interceptor",
        "lib/modules/platform/file_picker",
        "lib/modules/platform/online_video_player",
        "lib/modules/platform/webview"
      ],
      "acceptance": [
        "web_host_release_build",
        "browser_capability_adapters",
        "browser_safe_fallbacks",
        "web_module_matrix_updated"
      ],
      "evidence": [
        "Web release build completes from apps/flutter_forge",
        "Chrome tests verify in-app navigation and native-only module filtering",
        "Dio interceptor uses an in-memory Web transport for its existing login and article workflow",
        "file picker uses file_selector_web for one unrestricted file and displays only its filename",
        "online video uses a same-origin controlled media asset and waits for a user play gesture",
        "Web release uses local CanvasKit, no service worker registration and a timed loading shell",
        "Safari Release keeps both Isolate modules unavailable because their progress lifecycle did not execute reliably",
        "Web exposes bounded G-code parsing only. GPU rendering, WebView and USB remain unavailable",
        "conditional imports keep native-only implementations out of the Web compilation path"
      ]
    },
    {
      "id": "android_usb_permission_boundary",
      "priority": 10,
      "status": "completed",
      "depends_on": [
        "android_host"
      ],
      "targets": [
        "apps/flutter_forge/android/app/src/main/kotlin",
        "apps/flutter_forge/android/app/src/main/AndroidManifest.xml",
        "apps/flutter_forge/lib/modules/platform/usb_detector",
        "apps/flutter_forge/test/modules/platform/usb_detector"
      ],
      "acceptance": [
        "usb_permission_denied_is_observable",
        "device_enumeration_falls_back_without_crash",
        "android_usb_channel_contract_tested"
      ],
      "evidence": [
        "current Android MainActivity reports permission-safe USB enumeration",
        "USB service preserves devices when optional fields are unavailable",
        "Android USB service tests pass and APK builds successfully"
      ]
    },
    {
      "id": "module_scaffold_generation",
      "priority": 11,
      "status": "completed",
      "targets": [
        "tool/module_scaffold.dart",
        "tool/module_scaffold_test.dart"
      ],
      "acceptance": [
        "preview_does_not_write_formal_module",
        "apply_generates_module_entry_and_learning_page",
        "generated_analysis_contract_is_valid",
        "invalid_module_arguments_fail_with_usage_code",
        "route_registration_remains_explicit"
      ],
      "evidence": [
        "module_scaffold_test passes preview/apply and contract assertions",
        "dart analyze passes for scaffold CLI and acceptance test",
        "route registration remains outside scaffold automatic writes"
      ]
    },
    {
      "id": "pc_window_lifecycle_baseline",
      "priority": 3,
      "status": "completed",
      "targets": [
        "desktop_multi_window",
        "lib/shared/multi_window",
        "lib/app/module_home_page.dart"
      ],
      "acceptance": [
        "three_category_windows",
        "close_reopen",
        "no_black_surface",
        "no_invalid_engine_handle"
      ]
    },
    {
      "id": "pc_build_matrix",
      "priority": 4,
      "status": "completed",
      "targets": [
        "macos",
        "windows"
      ],
      "acceptance": [
        "macos_release_build",
        "windows_release_build",
        "pc_quality_gate"
      ]
    },
    {
      "id": "flutter_scene_3d_macos_baseline",
      "priority": 13,
      "status": "completed",
      "targets": [
        "apps/flutter_forge/lib/modules/ui/flutter_scene_3d",
        "apps/flutter_forge/macos/Runner/Info.plist"
      ],
      "acceptance": [
        "interactive_cuboid_first_frame",
        "orbit_zoom_pause_reset",
        "macos_catalog_admission",
        "quality_gate"
      ],
      "evidence": [
        "macOS debug host rendered the cuboid with the Impeller Metal backend",
        "manual acceptance confirmed the rendered scene and camera controls",
        "quality gate passed all six stages on 2026-09-13",
        "Windows, mobile and Web remain unavailable pending separate evidence"
      ]
    },
    {
      "id": "scene_viewer_package_and_p0_diagnostics",
      "priority": 21,
      "status": "completed",
      "targets": [
        "packages/forge_scene_viewer",
        "apps/flutter_forge/lib/modules/ui/flutter_scene_3d",
        "apps/flutter_forge/integration_test/flutter_scene_3d_diagnostics_test.dart"
      ],
      "acceptance": [
        "workspace_viewer_package_with_app_owned_teaching_and_platform_policy",
        "render_call_cpu_and_window_timing_metrics_with_explicit_scope",
        "demand_continuous_manual_and_single_frame_controls",
        "bounded_sampling_and_metadata_only_pass_capture",
        "idle_repaint_isolation_and_lifecycle_cleanup",
        "macos_profile_real_gpu_flow",
        "quality_gate"
      ],
      "evidence": [
        "Package and app targeted tests cover sampling, render scheduling, UI isolation, visibility, and disposal",
        "macOS Profile flow verifies five-second idle stability, one-call redraw, fixed-pose continuous mode, and two captured render passes",
        "GPU time, memory, backend identity, and draw calls remain unmeasured; no Windows or Android host acceptance is inferred"
      ]
    },
    {
      "id": "flutter_scene_3d_camera_motion",
      "priority": 14,
      "status": "pending",
      "targets": [
        "apps/flutter_forge/lib/modules/ui/flutter_scene_3d",
        "apps/flutter_forge/test/modules/ui/flutter_scene_3d",
        "apps/flutter_forge/integration_test/flutter_scene_3d_flow_test.dart"
      ],
      "acceptance": [
        "bounded_two_axis_orbit",
        "direct_manipulation_takeover",
        "bounded_inertial_coasting",
        "keyboard_and_reduced_motion",
        "macos_motion_visual_acceptance"
      ],
      "evidence": [
        "controller and widget automation pass for takeover, bounds, inertia, mode comparison and reduced motion",
        "expanded zoom bounds and the single-scene orientation thumbnail have controller and widget coverage",
        "macOS Debug build passes and the real window renders the updated 3D first frame",
        "macOS pointer, keyboard and motion-feel acceptance remains required for completion"
      ]
    },
    {
      "id": "flutter_scene_3d_scene_picking",
      "priority": 15,
      "status": "pending",
      "targets": [
        "apps/flutter_forge/lib/modules/ui/flutter_scene_3d",
        "apps/flutter_forge/test/modules/ui/flutter_scene_3d"
      ],
      "acceptance": [
        "nearest_visible_part_selection",
        "drag_does_not_select",
        "selection_highlight_and_details",
        "focus_selected_part",
        "clear_selection",
        "macos_retina_pointer_acceptance"
      ],
      "evidence": [
        "selection state and widget focus flow have automated coverage",
        "runtime uses screenPointToRay and Scene.raycast without physics",
        "macOS Retina pointer and rendered highlight acceptance remains required"
      ]
    },
    {
      "id": "flutter_scene_3d_windows_admission",
      "priority": 16,
      "status": "pending",
      "targets": [
        "apps/flutter_forge/windows/runner/main.cpp",
        "apps/flutter_forge/lib/modules/ui/flutter_scene_3d",
        "apps/flutter_forge/test/modules/ui/flutter_scene_3d",
        "apps/flutter_forge/integration_test/flutter_scene_3d_flow_test.dart"
      ],
      "acceptance": [
        "windows_catalog_and_route_admission",
        "desktop_3d_viewer_automated_ui_flow",
        "windows_debug_and_release_build",
        "impeller_flutter_gpu_first_frame",
        "windows_pointer_keyboard_and_dpi",
        "selection_highlight_and_focus",
        "windows_installer_launch"
      ],
      "evidence": [
        "Windows runner enables Flutter GPU through DartProject",
        "catalog and route contract admits macOS and Windows",
        "desktop integration flow covers navigation, camera input, selection, focus, clear and return",
        "Windows host build, GPU, DPI, interaction, and installer evidence remains required"
      ]
    },
    {
      "id": "flutter_scene_3d_android_view_only_admission",
      "priority": 17,
      "status": "pending",
      "targets": [
        "apps/flutter_forge/android/app/src/main/AndroidManifest.xml",
        "apps/flutter_forge/lib/modules/ui/flutter_scene_3d",
        "apps/flutter_forge/test/modules/ui/flutter_scene_3d"
      ],
      "acceptance": [
        "android_flutter_gpu_enabled",
        "android_catalog_and_route_admission",
        "android_view_only_scene",
        "android_controls_selection_and_focus_hidden",
        "android_debug_apk_build",
        "android_gpu_first_frame_manual_evidence"
      ],
      "evidence": [
        "Android manifest enables Flutter GPU",
        "module policy limits Android to automatic view-only rendering",
        "catalog and widget contracts cover Android admission and hidden controls",
        "Android emulator or device automation is intentionally deferred by scope",
        "Android host build and GPU first-frame evidence remains required"
      ]
    },
    {
      "id": "android_online_video_playback",
      "priority": 18,
      "status": "pending",
      "targets": [
        "apps/flutter_forge/android/app/src/main/AndroidManifest.xml",
        "apps/flutter_forge/lib/modules/platform/online_video_player",
        "apps/flutter_forge/test/modules/platform/online_video_player"
      ],
      "acceptance": [
        "android_catalog_and_route_admission",
        "android_release_internet_permission",
        "compact_video_controls",
        "android_debug_apk_build",
        "android_real_video_playback"
      ],
      "evidence": [
        "video_player_android is registered in GeneratedPluginRegistrant",
        "main Android manifest grants INTERNET for release playback",
        "catalog and 320dp widget contracts cover Android entry",
        "Android device playback evidence remains required"
      ]
    },
    {
      "id": "android_file_picker_admission",
      "priority": 19,
      "status": "pending",
      "targets": [
        "packages/file_picker_bridge",
        "apps/flutter_forge/lib/modules/platform/file_picker",
        "apps/flutter_forge/test/modules/platform/file_picker"
      ],
      "acceptance": [
        "android_catalog_and_route_admission",
        "android_file_selector_backend",
        "compact_file_picker_layout",
        "android_debug_apk_build",
        "android_real_device_pick_and_cancel"
      ],
      "evidence": [
        "file_picker_bridge selects file_selector on Android",
        "file_selector_android is registered in GeneratedPluginRegistrant",
        "catalog and compact widget contracts cover Android entry",
        "Android real-device document provider behavior remains required"
      ]
    },
    {
      "id": "platform_snapshot_guarded_routes",
      "priority": 20,
      "status": "completed",
      "targets": [
        "apps/flutter_forge/lib/module_registry",
        "apps/flutter_forge/lib/app",
        "apps/flutter_forge/test/shared"
      ],
      "acceptance": [
        "process_immutable_platform_snapshot",
        "five_product_target_platforms",
        "excluded_platform_contract",
        "stable_guarded_module_routes",
        "unsupported_module_explanation",
        "android_debug_apk_build",
        "web_release_build"
      ],
      "evidence": [
        "bootstrap injects one AppPlatformSnapshot into Router and ProviderScope",
        "module contracts use target_platforms and excluded_platforms",
        "guarded route tests cover supported and unsupported module paths",
        "bare analyze and full test suite pass",
        "Android debug APK and Web release builds pass",
        "iOS is modeled but has no host directory or build evidence"
      ]
    }
  ],
  "quality_gate": [
    "node tool/validate_agent_docs.js",
    "dart format --output=none --set-exit-if-changed .",
    "flutter analyze:no_issue",
    "logic_change:targeted_test",
    "teaching_ui_change:visual_evidence"
  ],
  "deferred_queue": [
    "widget_test_coverage",
    "recommended_module_visual_evidence",
    "flutter_scene_3d_model_loading",
    "flutter_scene_3d_material_lighting"
  ]
}
