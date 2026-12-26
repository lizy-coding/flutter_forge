{
  "schema": "vibecoding.harness.ai_analysis.v2",
  "mode": "module_contract",
  "node": {
    "id": "flutter_forge_app.modules.ui.agent_lab",
    "kind": "learning_module",
    "package": "flutter_forge_app",
    "path": "lib/modules/ui/agent_lab",
    "status": "ready"
  },
  "route": "/agent-lab",
  "category": "ui",
  "platform_support": {
    "target_platforms": [
      "android",
      "iOS",
      "macOS",
      "web",
      "windows"
    ],
    "excluded_platforms": [],
    "required_capabilities": [],
    "unreviewed_dependencies": [],
    "optional_capabilities": [],
    "reasons": [],
    "restriction": null,
    "features": {}
  },
  "entrypoints": [
    "module_entry.dart"
  ],
  "owns": [
    "module_entry",
    "offline_agent_loop",
    "delivery_simulation",
    "local_tool_evaluation"
  ],
  "depends": [
    "shared_learning",
    "forge_agent_core"
  ],
  "children": [],
  "analysis_parent": "lib/modules/ui/AI_ANALYSIS.md",
  "contracts": {
    "no_natural_language": true,
    "doc_consumer": "coding_agent",
    "doc_mode": "machine_contract"
  },
  "validation": [
    "flutter analyze",
    "flutter test test/modules/ui/agent_lab"
  ]
}
