{
  "schema": "vibecoding.harness.ai_analysis.v2",
  "mode": "index",
  "node": {
    "id": "flutter_forge_app.modules.ui",
    "kind": "module_category_index",
    "package": "flutter_forge_app",
    "path": "lib/modules/ui",
    "status": "active"
  },
  "entrypoints": [
    "gcode_visualizer",
    "adsorption_line",
    "download_animation",
    "font_picker",
    "agent_lab",
    "genui_workbench",
    "workflow_workbench",
    "shader_playground",
    "flutter_scene_3d"
  ],
  "owns": [
    "ui_animation_custom_paint_3d_scene"
  ],
  "depends": [
    "shared_learning",
    "gcode_core",
    "forge_scene_viewer",
    "file_picker_bridge",
    "module_registry",
    "provider",
    "go_router",
    "forge_agent_core",
    "genui",
    "a2ui_core",
    "json_schema_builder",
    "dio",
    "shared_table",
    "shared_workflows",
    "forge_articles"
  ],
  "children": [
    "gcode_visualizer/AI_ANALYSIS.md",
    "adsorption_line/AI_ANALYSIS.md",
    "download_animation/AI_ANALYSIS.md",
    "font_picker/AI_ANALYSIS.md",
    "agent_lab/AI_ANALYSIS.md",
    "genui_workbench/AI_ANALYSIS.md",
    "workflow_workbench/AI_ANALYSIS.md",
    "shader_playground/AI_ANALYSIS.md",
    "flutter_scene_3d/AI_ANALYSIS.md"
  ],
  "contracts": {
    "no_natural_language": true,
    "doc_consumer": "coding_agent",
    "doc_mode": "machine_contract"
  },
  "validation": [
    "flutter analyze"
  ]
}
