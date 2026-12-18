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
      "iOS"
    ],
    "required_capabilities": [
      "gcode_parse"
    ],
    "unreviewed_dependencies": [],
    "optional_capabilities": [
      "gcode_render"
    ],
    "reasons": [
      {
        "capability": "gcode_parse",
        "reason": "bounded_xyz_parser_with_selected_file_stream",
        "sources": [
          "apps/flutter_forge/lib/modules/ui/gcode_visualizer/pages/gcode_parser_page.dart",
          "packages/file_picker_bridge/lib/src/file_picker_service.dart"
        ]
      },
      {
        "capability": "gcode_render",
        "reason": "gcode_xy_xyz_android_api29_arm64_gpu_or_macos",
        "sources": [
          "apps/flutter_forge/lib/modules/ui/gcode_visualizer/pages/gcode_topic_page.dart",
          "packages/forge_scene_viewer/lib/src/android_gpu_host.dart"
        ]
      }
    ],
    "restriction": null,
    "features": {
      "gcode_render": {
        "platforms": [
          "android",
          "macOS"
        ],
        "reason": "gcode_xy_xyz_android_api29_arm64_gpu_or_macos",
        "sources": [
          "apps/flutter_forge/lib/modules/ui/gcode_visualizer/pages/gcode_topic_page.dart",
          "packages/forge_scene_viewer/lib/src/android_gpu_host.dart"
        ]
      },
      "gcode_raster_compare": {
        "platforms": [
          "macOS"
        ],
        "reason": "gcode_raster_and_comparison_macos_only",
        "sources": [
          "apps/flutter_forge/lib/modules/ui/gcode_visualizer/module_entry.dart",
          "apps/flutter_forge/pubspec.yaml"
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
