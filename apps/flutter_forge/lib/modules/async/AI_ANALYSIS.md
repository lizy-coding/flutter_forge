{
  "schema": "vibecoding.harness.ai_analysis.v2",
  "mode": "index",
  "node": {
    "id": "flutter_forge_app.modules.async",
    "kind": "module_category_index",
    "package": "flutter_forge_app",
    "path": "lib/modules/async",
    "status": "active"
  },
  "entrypoints": [
    "stream_subscription",
    "stream_event_replay",
    "observation_recovery",
    "isolate_basic",
    "isolate_task_manager"
  ],
  "owns": [
    "async_concurrency"
  ],
  "depends": [
    "shared_learning",
    "module_registry",
    "go_router",
    "forge_agent_core"
  ],
  "children": [
    "stream_subscription/AI_ANALYSIS.md",
    "stream_event_replay/AI_ANALYSIS.md",
    "observation_recovery/AI_ANALYSIS.md",
    "isolate_basic/AI_ANALYSIS.md",
    "isolate_task_manager/AI_ANALYSIS.md"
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
