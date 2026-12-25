{
  "schema": "vibecoding.harness.ai_analysis.v2",
  "mode": "module_contract",
  "node": {
    "id": "flutter_forge_app.modules.async.stream_event_replay",
    "kind": "learning_module",
    "package": "flutter_forge_app",
    "path": "lib/modules/async/stream_event_replay",
    "status": "ready"
  },
  "route": "/stream-event-replay",
  "category": "async",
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
    "module_ui",
    "module_docs"
  ],
  "depends": [
    "shared_learning",
    "forge_agent_core"
  ],
  "children": [],
  "analysis_parent": "lib/modules/async/AI_ANALYSIS.md",
  "contracts": {
    "no_natural_language": true,
    "doc_consumer": "coding_agent",
    "doc_mode": "machine_contract"
  },
  "validation": [
    "flutter analyze",
    "flutter test test/modules/async/stream_event_replay"
  ]
}
