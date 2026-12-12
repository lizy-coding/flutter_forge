{
  "schema": "vibecoding.harness.ai_analysis.v2",
  "mode": "module_contract",
  "node": {
    "id": "flutter_forge_app.modules.ui.gcode_visualizer",
    "kind": "learning_module",
    "package": "flutter_forge_app",
    "path": "lib/modules/ui/gcode_visualizer",
    "status": "ready"
  },
  "route": "/gcode-visualizer",
  "category": "ui",
  "platform_support": {
    "target_platforms": [
      "android",
      "iOS",
      "macOS",
      "web",
      "windows"
    ],
    "excluded_platforms": [
      "android",
      "iOS",
      "web",
      "windows"
    ],
    "required_capabilities": [
      "gcode_render",
      "scene_render",
      "file_selection"
    ],
    "unreviewed_dependencies": [],
    "optional_capabilities": [],
    "reasons": [
      {
        "capability": "gcode_render",
        "reason": "macos_gcode_adapter_only",
        "sources": [
          "apps/flutter_forge/lib/modules/ui/gcode_visualizer/module_entry.dart",
          "apps/flutter_forge/pubspec.yaml"
        ]
      },
      {
        "capability": "scene_render",
        "reason": "scene_gpu_adapters",
        "sources": [
          "packages/forge_scene_viewer/lib/src/scene_runtime.dart",
          "apps/flutter_forge/android/app/src/main/AndroidManifest.xml",
          "apps/flutter_forge/windows/runner/main.cpp",
          "apps/flutter_forge/lib/modules/ui/flutter_scene_3d/module_entry.dart"
        ]
      },
      {
        "capability": "file_selection",
        "reason": "file_bridge_adapters_web_filename_only",
        "sources": [
          "packages/file_picker_bridge/lib/file_picker_bridge.dart"
        ]
      }
    ],
    "restriction": null,
    "features": {
      "scene_controls": {
        "platforms": [
          "macOS"
        ],
        "reason": "desktop_scene_controls_android_view_only",
        "sources": [
          "apps/flutter_forge/lib/modules/ui/flutter_scene_3d/scene_interaction_mode.dart"
        ]
      }
    }
  },
  "entrypoints": [
    "module_entry.dart",
    "pages",
    "widgets",
    "state"
  ],
  "owns": [
    "module_entry",
    "module_ui",
    "module_docs"
  ],
  "depends": [
    "shared_learning",
    "gcode_core",
    "forge_scene_viewer",
    "file_picker_bridge",
    "module_registry"
  ],
  "children": [],
  "analysis_parent": "lib/modules/ui/AI_ANALYSIS.md",
  "contracts": {
    "no_natural_language": true,
    "doc_consumer": "coding_agent",
    "doc_mode": "machine_contract"
  },
  "validation": [
    "flutter analyze"
  ]
}
