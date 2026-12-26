import 'dart:async';

import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:material_ui/material_ui.dart' show ChangeNotifier;

import 'delivery.dart';
import 'execution_trace.dart';

export 'execution_trace.dart';

enum Lane {
  script('固定脚本', '按预设顺序向右四次，再确认交付。'),
  model('模型调工具', '根据当前地图计算每个动作的价值，直接调用允许的工具。'),
  semantics('语义按钮', '同一模型按语义标签查找当前页面的按钮，通过按钮回调执行。');

  const Lane(this.label, this.description);
  final String label;
  final String description;
}

enum Outcome {
  success('成功'),
  blocked('动作被拒绝'),
  unreachable('无可达路径'),
  invalid('无效工具'),
  timeout('超时'),
  budget('步数用尽'),
  takeover('人工接管'),
  unavailable('不支持'),
  failed('执行失败');

  const Outcome(this.label);
  final String label;
}

typedef Decision = String? Function(ExperimentSnapshot view);
typedef SemanticInvoke = void Function(Tool tool, void Function() grant);
typedef Trial = ({
  Lane lane,
  Scenario scenario,
  Outcome outcome,
  int calls,
  int attempts,
  int micros,
  bool benchmark,
  String reason,
  List<Entry> trace,
});
typedef _Case = ({Lane lane, Scenario scenario});

class AgentSession extends ChangeNotifier {
  AgentSession({
    this.semanticInvoke,
    Decision? decision,
    this.interval = const Duration(milliseconds: 190),
    this.budget = const Duration(seconds: 12),
    this.maxCalls = 10,
  }) : _decision = decision;
  final SemanticInvoke? semanticInvoke;
  final Decision? _decision;
  final Duration interval;
  final Duration budget;
  final int maxCalls;
  static const _script = [
    Tool.east,
    Tool.east,
    Tool.east,
    Tool.east,
    Tool.deliver,
  ];

  var _scenario = Scenario.detour;
  var _lane = Lane.model;
  var _board = DeliveryBoard(Scenario.detour);
  final _log = <Entry>[];
  final _history = <Trial>[];
  final _cost = Stopwatch();
  final _queue = <_Case>[];
  final _assessment = <Trial>[];
  bool _evaluating = false;
  bool _staleInjected = false;
  int _runId = 1;
  int _sequence = 0;
  int _lastMicros = 0;
  static int get caseCount => Scenario.values.length * Lane.values.length;
  bool get evaluating => _evaluating;
  List<Trial> get assessment => List.unmodifiable(_assessment);
  Timer? _timer;
  Timer? _limit;
  int _generation = 0;
  bool _disposed = false;
  bool _active = false;
  bool _busy = false;
  bool _auto = false;
  bool _benchmark = false;
  Phase _phase = Phase.observe;
  ExperimentSnapshot? _view;
  Tool? _proposal;
  int _calls = 0;
  int _attempts = 0;
  Outcome? _outcome;
  String _reason = '等待开始';
  Scenario get scenario => _scenario;
  Lane get lane => _lane;
  DeliveryBoard get board => _board;
  Phase get phase => _phase;
  Tool? get proposal => _proposal;
  bool get active => _active;
  bool get auto => _auto;
  bool get busy => _busy;
  bool get comparing => _benchmark && _active;
  int get calls => _calls;
  int get attempts => _attempts;
  Outcome? get outcome => _outcome;
  String get reason => _reason;
  List<Entry> get log => List.unmodifiable(_log);
  List<Trial> get history => List.unmodifiable(_history);
  bool _current(int generation) =>
      !_disposed && _generation == generation && _active;

  void _note(
    String text, {
    Signal signal = Signal.normal,
    Tool? tool,
    ToolReceipt? receipt,
    int? expectedCell,
    Map<Tool, double> scores = const {},
    BoardReading? before,
    BoardReading? after,
  }) {
    final current = after ?? BoardReading(_board.snapshot);
    final micros = _cost.elapsedMicroseconds;
    _log.add(
      Entry(
        run: _runId,
        step: ++_sequence,
        phase: _phase,
        summary: text,
        before: before ?? _log.lastOrNull?.after ?? current,
        after: current,
        tool: tool,
        receipt: receipt,
        expectedCell: expectedCell,
        scores: scores,
        signal: signal,
        micros: micros - _lastMicros,
      ),
    );
    _lastMicros = micros;
    if (_log.length > 64) _log.removeAt(0);
  }

  void _invalidate() {
    _generation++;
    _timer?.cancel();
    _limit?.cancel();
    _timer = null;
    _limit = null;
    _active = false;
    _auto = false;
    _busy = false;
    _cost.stop();
  }

  void _fresh() {
    _invalidate();
    unawaited(_board.close());
    _board = DeliveryBoard(_scenario);
    _cost.reset();
    _runId++;
    _lastMicros = _sequence = 0;
    _staleInjected = false;
    _log.clear();
    _view = null;
    _proposal = null;
    _phase = Phase.observe;
    _calls = 0;
    _attempts = 0;
    _outcome = null;
    _reason = '等待开始';
  }

  void select({Lane? lane, Scenario? scenario}) {
    if (_disposed || active) return;
    _lane = lane ?? _lane;
    _scenario = scenario ?? _scenario;
    _fresh();
    notifyListeners();
  }

  void reset() {
    if (_disposed) return;
    if (active) takeOver();
    select();
  }

  void clearScores() {
    if (active || _disposed) return;
    _history.clear();
    _assessment.clear();
    notifyListeners();
  }

  int _begin(bool automatic) {
    _fresh();
    _active = true;
    _auto = automatic;
    _reason = '实验进行中';
    final gen = _generation;
    if (automatic) {
      _limit = Timer(budget, () {
        if (_current(gen)) _finish(Outcome.timeout, '超过本轮时间预算');
      });
      // A listener can synchronously stop or replace this run.
      _schedule();
    }
    notifyListeners();
    return gen;
  }

  void run({bool compare = false}) {
    if (_disposed || active) return;
    _queue.clear();
    _benchmark = compare;
    if (!compare) {
      _begin(true);
      return;
    }
    _enqueue(_scenario);
    _nextCase();
  }

  void evaluate() {
    if (_disposed || active) return;
    _queue.clear();
    _assessment.clear();
    _evaluating = _benchmark = true;
    for (final scene in Scenario.values) {
      _enqueue(scene);
    }
    _nextCase();
  }

  void _enqueue(Scenario scene) {
    for (final lane in Lane.values) {
      _queue.add((scenario: scene, lane: lane));
    }
  }

  void _nextCase() {
    final next = _queue.removeAt(0);
    _scenario = next.scenario;
    _lane = next.lane;
    _begin(true);
  }

  void _schedule() {
    if (!active || !_auto || _disposed) return;
    final gen = _generation;
    final delay = _evaluating && interval > const Duration(milliseconds: 80)
        ? const Duration(milliseconds: 80)
        : interval;
    _timer = Timer(delay, () {
      if (_current(gen)) unawaited(_advance());
    });
  }

  Future<void> step() async {
    if (_disposed || _busy || _auto) return;
    if (!active) {
      _benchmark = false;
      _queue.clear();
      final gen = _begin(false);
      if (!_current(gen)) return;
    }
    await _advance();
  }

  void takeOver() {
    if (_disposed || !active) return;
    _queue.clear();
    _finish(Outcome.takeover, '已停止自动操作，可手动继续');
  }

  void manual(Tool tool) {
    if (_disposed || !_board.allows(tool)) return;
    final target = _board.target;
    if (active) takeOver();
    // Takeover listeners may already have started a different trial.
    if (_disposed || target != _board.target) return;
    final before = BoardReading(_board.snapshot);
    final receipt = _board.dispatch(ExperimentAction(target, tool.name));
    if (receipt.status != ActionStatus.applied) return;
    _proposal = null;
    _outcome = null;
    _phase = Phase.act;
    _note(
      '手动 · ${tool.label} → ${coordinate(_board.cell)}',
      signal: Signal.manual,
      before: before,
      tool: tool,
      receipt: ToolReceipt.acknowledged,
    );
    _reason = _board.delivered ? '手动交付完成，未计入自动成功' : '手动操作中，重新运行将从 A2 开始';
    notifyListeners();
  }

  void _finish(
    Outcome result,
    String message, {
    Signal signal = Signal.normal,
    int? expectedCell,
  }) {
    if (!active || _disposed) return;
    _invalidate();
    _outcome = result;
    _reason = message;
    _note(
      '${result.label} · $message',
      signal: signal,
      expectedCell: expectedCell,
      tool: _proposal,
    );
    _history.add((
      lane: _lane,
      scenario: _scenario,
      outcome: result,
      calls: _calls,
      attempts: _attempts,
      micros: _cost.elapsedMicroseconds,
      benchmark: _benchmark,
      reason: message,
      trace: log,
    ));
    if (_evaluating) _assessment.add(_history.last);
    if (_history.length > 36) _history.removeAt(0);
    if (_queue.isNotEmpty) {
      _nextCase();
    } else {
      _evaluating = false;
      notifyListeners();
    }
  }

  void _observe() {
    if (_lane == Lane.semantics && semanticInvoke == null) {
      _finish(Outcome.unavailable, '当前环境没有语义按钮适配器');
      return;
    }

    // Replay the actual previous sample once, without rewinding the board.
    final delayed =
        _scenario == Scenario.stale &&
        !_staleInjected &&
        _board.revision == 1 &&
        _view != null;
    if (delayed) {
      _staleInjected = true;
    } else {
      _view = _board.snapshot;
    }
    final obs = _view!.observation!;
    final mask = obs.values['mask'] as int;
    final closedCells = [
      for (var i = 0; i < cells; i++)
        if (blocked(mask, i)) coordinate(i),
    ];
    final roads = closedCells.isEmpty ? '通道开放' : '封路 ${closedCells.join('、')}';
    _note(
      '${delayed ? "迟到快照 · " : ""}${coordinate(obs.values['cell'] as int)} · $roads · ${_view!.available.length} 个可用工具',
      after: BoardReading(_view!),
    );
    _phase = Phase.plan;
  }

  void _plan(int gen) {
    final view = _view!;
    String? name;
    Map<Tool, double> scores = const {};
    if (_lane == Lane.script) {
      name = _script.elementAtOrNull(_calls)?.name;
    } else if (_decision != null) {
      name = _decision(view);
    } else {
      final values = const TablePolicy().scores(view);
      scores = values;
      var best = double.negativeInfinity;
      for (final item in values.entries) {
        if (item.value > best) {
          best = item.value;
          name = item.key.name;
        }
      }
    }
    if (!_current(gen)) return;
    if (name == null) {
      _finish(Outcome.unreachable, '当前地图无可达路线，请切换场景');
      return;
    }
    final tool = Tool.named(name);
    if (tool == null || !_board.descriptor.actions.containsKey(name)) {
      _finish(Outcome.invalid, '工具未注册，已拒绝执行');
      return;
    }
    _proposal = tool;
    _note(
      '${_lane == Lane.script ? '预设指令' : TablePolicy.version} → ${tool.label}（$name）',
      scores: scores,
      tool: tool,
      after: BoardReading(view),
    );
    _phase = Phase.act;
  }

  Future<void> _act(int gen) async {
    final view = _view!;
    final tool = _proposal!;
    if (view.target != _board.target) {
      _note('拒绝过期计划 · 未调用工具，重新观察', signal: Signal.staleRejected, tool: tool);
      _proposal = null;
      _phase = Phase.observe;
      return;
    }
    if (_attempts >= maxCalls) {
      _finish(Outcome.budget, '未能在预算内交付');
      return;
    }
    _attempts++;
    if (!view.available.contains(tool.name)) {
      _finish(Outcome.blocked, '${tool.label}不可用，保留现场供手动接管');
      return;
    }

    // Only a single synchronous button callback may consume this grant.
    // An adapter cannot save it and use it after a reset or manual takeover.
    Future<ToolReceipt>? pending;
    var open = true;
    void grant() {
      if (!open ||
          pending != null ||
          !_current(gen) ||
          _board.target != view.target) {
        return;
      }
      _calls++;
      pending = _board.send(tool, view.target);
    }

    try {
      if (_lane == Lane.semantics) {
        semanticInvoke!(tool, grant);
      } else {
        grant();
      }
    } finally {
      open = false;
    }
    if (!_current(gen)) return;
    final receipt = pending;
    if (receipt == null) {
      _finish(Outcome.failed, '语义按钮未命中，未执行工具');
      return;
    }
    final ack = await receipt;
    if (!_current(gen)) return;
    if (ack == ToolReceipt.rejected) {
      _finish(Outcome.failed, '执行未通过回执校验');
      return;
    }
    final missing = ack == ToolReceipt.missing;
    final name = _lane == Lane.semantics ? tool.semanticLabel : tool.name;
    final before = BoardReading(view);
    _note(
      missing ? '$name · 回执丢失，重新读取状态，不重发' : '$name · 收到回执',
      signal: missing ? Signal.missingAck : Signal.normal,
      tool: tool,
      receipt: ack,
      expectedCell: destination(before.cell, tool, before.mask),
    );
    _phase = Phase.verify;
  }

  void _verify() {
    final previous = _view!;
    final snapshot = _board.snapshot;
    final observed = snapshot.observation;
    final before = previous.observation!.values;
    final expected = destination(
      before['cell'] as int,
      _proposal!,
      before['mask'] as int,
    );
    if (observed == null ||
        observed.target != snapshot.target ||
        previous.target.sessionId != observed.target.sessionId ||
        observed.target.revision != previous.target.revision + 1 ||
        observed.values['cell'] != expected ||
        observed.values['delivered'] != (_proposal == Tool.deliver)) {
      _finish(
        Outcome.failed,
        '实际状态和预期不符，已停止',
        signal: Signal.mismatch,
        expectedCell: expected,
      );
      return;
    }
    if (observed.values['cell'] == goal &&
        observed.values['delivered'] == true) {
      _finish(Outcome.success, '已在 E2 确认交付', expectedCell: expected);
      return;
    }
    _note(
      '位置匹配，${before['mask'] != observed.values['mask'] ? '道路已变化' : '尚未交付'}',
      tool: _proposal,
      expectedCell: expected,
    );
    _proposal = null;
    _phase = Phase.observe;
  }

  Future<void> _advance() async {
    if (_busy || !active || _disposed) return;
    final gen = _generation;
    _busy = true;
    _cost.start();
    try {
      switch (_phase) {
        case Phase.observe:
          _observe();
        case Phase.plan:
          _plan(gen);
        case Phase.act:
          await _act(gen);
        case Phase.verify:
          _verify();
      }
    } on TimeoutException {
      if (_current(gen)) _finish(Outcome.timeout, '工具未及时返回');
    } catch (_) {
      if (_current(gen)) _finish(Outcome.failed, '本地决策或工具异常，可手动继续');
    } finally {
      if (_current(gen)) {
        _cost.stop();
        _busy = false;
        _schedule();
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _queue.clear();
    _invalidate();
    unawaited(_board.close());
    super.dispose();
  }
}
