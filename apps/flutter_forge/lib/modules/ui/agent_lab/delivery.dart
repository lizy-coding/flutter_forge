import 'package:forge_agent_core/forge_agent_core.dart';

enum Scenario {
  clear('直达', '中间通道全程开放。'),
  detour('临时封路', '第一步后 C2 封闭，需绕行。'),
  sealed('完全阻断', '第一步后整列 C 封闭，目标不可达。'),
  lostAck('回执丢失', '第一步已移动，但收不到回执。读取实际位置再决定，避免重复移动。'),
  stale('状态过期', '第二次规划收到旧快照。执行前检查版本，丢弃旧计划并重新观察。'),
  mismatch('结果不符', '第一步收到成功回执，包裹却留在原地。对比预期和实测，停止并等待接管。');

  const Scenario(this.title, this.hint);
  final String title;
  final String hint;
}

enum Tool {
  east('向右', 1),
  north('向上', -5),
  south('向下', 5),
  west('向左', -1),
  deliver('确认交付', 0);

  const Tool(this.label, this.delta);
  final String label;
  final int delta;
  String get semanticLabel => '配送指令 · $label';
  static Tool? named(String? name) =>
      values.where((t) => t.name == name).firstOrNull;
}

const columns = 5;
const cells = 15;
const start = 5;
const goal = 9;
String coordinate(int cell) =>
    '${String.fromCharCode(65 + cell % columns)}${1 + cell ~/ columns}';
bool blocked(int mask, int cell) => mask & (1 << cell) != 0;

int? destination(int from, Tool tool, int obstacles) {
  if (tool == Tool.deliver) return from == goal ? goal : null;
  if (tool == Tool.east && from % columns == columns - 1 ||
      tool == Tool.west && from % columns == 0) {
    return null;
  }
  final next = from + tool.delta;
  return next < 0 || next >= cells || blocked(obstacles, next) ? null : next;
}

class _Floor {
  _Floor(this.scenario);
  final Scenario scenario;
  int cell = start;
  int mask = 0;
  int version = 0;
  bool delivered = false;
  bool ignoreNextMove = false;

  void commit(ExperimentAction action) {
    final tool = Tool.values.byName(action.name);
    if (!ignoreNextMove) cell = destination(cell, tool, mask)!;
    ignoreNextMove = false;
    delivered = tool == Tool.deliver;
    version++;
    if (version == 1) {
      mask = switch (scenario) {
        Scenario.clear ||
        Scenario.lostAck ||
        Scenario.stale ||
        Scenario.mismatch => 0,
        Scenario.detour => 1 << 7,
        Scenario.sealed => (1 << 2) | (1 << 7) | (1 << 12),
      };
    }
  }
}

enum ToolReceipt { acknowledged, missing, rejected }

/// One local board per trial. No external resources or arbitrary arguments.
class DeliveryBoard extends ExperimentPort {
  DeliveryBoard(Scenario scenario) : this._(_Floor(scenario));
  DeliveryBoard._(this._floor)
    : super(
        ExperimentDescriptor('agent.delivery.v1', {
          for (final tool in Tool.values) tool.name: {},
        }),
        commit: _floor.commit,
      );

  final _Floor _floor;
  int get cell => _floor.cell;
  int get mask => _floor.mask;
  bool get delivered => _floor.delivered;
  @override
  int get revision => _floor.version;

  bool allows(Tool tool) =>
      !closed && !delivered && destination(cell, tool, mask) != null;
  @override
  Rejection? validate(ExperimentAction action) {
    if (delivered) return Rejection.finished;
    final tool = Tool.named(action.name);
    return tool != null && allows(tool) ? null : Rejection.notReady;
  }

  @override
  ExperimentSnapshot get snapshot => ExperimentSnapshot(
    experimentId: descriptor.id,
    target: target,
    closed: closed,
    available: [
      for (final t in Tool.values)
        if (allows(t)) t.name,
    ],
    parameters: {'scenario': _floor.scenario.name, 'goal': goal},
    observation: closed
        ? null
        : Observation(target, 'local.delivery.board', {
            'cell': cell,
            'mask': mask,
            'delivered': delivered,
          }),
  );

  @override
  String actionSummary(ExperimentAction action) =>
      Tool.values.byName(action.name).label;
  @override
  String observationSummary(Observation result) =>
      '${coordinate(result.values['cell'] as int)} · ${result.values['delivered'] == true ? '已交付' : '运输中'}';
  @override
  String sampleSummary(ExperimentSnapshot sample) =>
      '${observationSummary(sample.observation!)} · ${sample.available.length} 个可用工具';

  // Each decision is a single, version-bound P1 demonstration step.
  Tool? _proposal;
  @override
  bool get canStart => _proposal != null && !closed && !running;
  @override
  List<DemoStep> get steps => [
    if (_proposal case final tool?)
      (name: tool.name, args: const <String, Object?>{}),
  ];

  Future<bool> execute(Tool tool, RevisionKey expected) async {
    if (expected != target || _proposal != null || !allows(tool)) return false;
    _proposal = tool;
    _floor.ignoreNextMove =
        revision == 0 && _floor.scenario == Scenario.mismatch;
    try {
      await startDemo();
      return !closed &&
          state == DemoState.completed &&
          target.revision == expected.revision + 1;
    } finally {
      _floor.ignoreNextMove = false;
      _proposal = null;
    }
  }

  /// Drop the acknowledgement only after the simulated transport committed.
  Future<ToolReceipt> send(Tool tool, RevisionKey expected) async {
    if (!await execute(tool, expected)) return ToolReceipt.rejected;
    if (_floor.scenario == Scenario.lostAck && expected.revision == 0) {
      return ToolReceipt.missing;
    }
    return ToolReceipt.acknowledged;
  }
}

/// A tiny local MDP. Synchronous Bellman backups over the observed map:
/// reward +10 for delivery, -1 for movement, discount 0.95.
/// Recompute on each observation; the planner never reads the future scenario.
class TablePolicy {
  static const version = 'Q-table v1';
  const TablePolicy();

  Map<Tool, double> scores(ExperimentSnapshot view) {
    if (view.closed || view.observation == null) return const {};
    final state = view.observation!.values;
    final mask = state['mask'] as int;
    final at = state['cell'] as int;
    var values = List<double>.filled(cells, double.negativeInfinity);
    final scores = <Tool, double>{};
    // Unreachable states stay at -infinity. A shortest simple route needs
    // at most cells - 1 moves plus the final delivery action.
    for (var sweep = 0; sweep < cells; sweep++) {
      final next = List<double>.filled(cells, double.negativeInfinity);
      for (var s = 0; s < cells; s++) {
        if (blocked(mask, s)) continue;
        for (final tool in Tool.values) {
          final to = destination(s, tool, mask);
          if (to == null) continue;
          final q = tool == Tool.deliver ? 10.0 : -1.0 + 0.95 * values[to];
          if (s == at &&
              sweep == cells - 1 &&
              view.available.contains(tool.name) &&
              q.isFinite) {
            scores[tool] = q;
          }
          if (q > next[s]) next[s] = q;
        }
      }
      values = next;
    }
    return Map.unmodifiable(scores);
  }
}
