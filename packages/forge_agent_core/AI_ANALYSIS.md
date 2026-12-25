{
  "schema": "vibecoding.harness.ai_analysis.v2",
  "mode": "package_contract",
  "node": {
    "id": "flutter_forge.workspace.forge_agent_core",
    "kind": "dart_package",
    "package": "forge_agent_core",
    "path": "packages/forge_agent_core",
    "status": "active"
  },
  "package_type": "dart_package",
  "workspace": {
    "member": true,
    "resolution": "workspace",
    "resolution_status": "active",
    "resolution_blocker": "none"
  },
  "entrypoints": [
    "lib/forge_agent_core.dart"
  ],
  "owns": [
    "experiment_session",
    "versioned_observations",
    "cancellable_demonstrations"
  ],
  "depends": [],
  "children": [],
  "contracts": {
    "no_natural_language": true,
    "doc_consumer": "coding_agent",
    "doc_mode": "machine_contract"
  },
  "validation": [
    "dart analyze",
    "flutter test"
  ],
  "test_status": "configured"
}
