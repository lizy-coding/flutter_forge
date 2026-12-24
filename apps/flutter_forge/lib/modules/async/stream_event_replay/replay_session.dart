import 'dart:async';

import 'package:forge_agent_core/forge_agent_core.dart';

import 'replay_scenario.dart';

typedef ReplayRow = ({ReplayEvent event, String decision});

/// The stream remains synchronous: a step and its decision share one commit.
class ReplaySession extends ExperimentPort {
  ReplaySession() : this._(_ReplayModel());
  ReplaySession._(this._model)
    : super(
        ExperimentDescriptor('stream.eventReplay', {
          'reset': {'scenario': 'search | reconnect'},
          'step': {},
        }),
        commit: _model.commit,
        release: _model.release,
      );
  final _ReplayModel _model;
  ReplayScenario get scenario => _model.scenario;
  List<ReplayRow> get timeline => _model.timeline;
  @override
  int get revision => _model._revision;
  @override
  ExperimentSnapshot get snapshot => ExperimentSnapshot(
    experimentId: descriptor.id,
    target: target,
    closed: closed,
    available: [if (!closed) 'reset', if (!closed && !_model.finished) 'step'],
    parameters: {'scenario': scenario.name},
    observation: closed
        ? null
        : Observation(target, 'replayReducer', {
            'step': _model._timeline.length,
            'generation': _model._generation,
            'latestArrival': _model._arrival,
            'currentResult': _model._current,
            'decision': _model._timeline.lastOrNull?.decision,
          }),
  );

  @override
  Rejection? validate(ExperimentAction action) {
    if (action.name == 'step') {
      return _model.finished ? Rejection.finished : null;
    }
    return ReplayScenario.values.any((s) => s.name == action.args['scenario'])
        ? null
        : Rejection.invalidArgs;
  }

  @override
  String actionSummary(ExperimentAction action) => action.name == 'reset'
      ? '从头回放 · ${scenario.title}'
      : _model._timeline.last.event.label;

  @override
  String observationSummary(Observation result) =>
      _model._timeline.lastOrNull?.decision ?? '等待第一个事件';

  @override
  String sampleSummary(ExperimentSnapshot sample) {
    final data = sample.observation!.values;
    return '事件 ${data['step']} · 到达 ${data['latestArrival'] ?? '等待'}'
        '\n有效结果 ${data['currentResult'] ?? '等待'}';
  }

  @override
  bool get canStart => !closed && !running;
  @override
  List<DemoStep> get steps => [
    (name: 'reset', args: {'scenario': scenario.name}),
    for (final _ in scenario.events)
      (name: 'step', args: const <String, Object?>{}),
  ];

  @override
  bool resetsHistory(ExperimentAction action) => action.name == 'reset';
}

class _ReplayModel {
  _ReplayModel() {
    _subscription = _events.stream.listen(_accept);
  }

  final _events = StreamController<ReplayEvent>(sync: true);
  late final StreamSubscription<ReplayEvent> _subscription;
  final _timeline = <ReplayRow>[];
  List<ReplayRow> get timeline => List.unmodifiable(_timeline);
  ReplayScenario _scenario = ReplayScenario.search;
  ReplayScenario get scenario => _scenario;
  int? _generation;
  String? _arrival;
  String? _current;
  int _revision = 0;

  bool get finished => _timeline.length == scenario.events.length;

  void _accept(ReplayEvent event) {
    final String decision;
    if (event.result == null) {
      _generation = event.generation;
      _arrival = null;
      _current = null;
      decision = '更新当前${scenario.generationLabel}';
    } else {
      _arrival = event.result;
      if (event.generation == _generation) {
        _current = event.result;
        decision = '接收，${scenario.generationLabel}匹配';
      } else {
        decision = '丢弃，属于旧${scenario.generationLabel}';
      }
    }
    _timeline.add((event: event, decision: decision));
  }

  void commit(ExperimentAction action) {
    if (action.name == 'step') {
      _events.add(scenario.events[_timeline.length]);
    } else {
      _scenario = ReplayScenario.values.byName(
        action.args['scenario'] as String,
      );
      _generation = null;
      _arrival = null;
      _current = null;
      _timeline.clear();
    }
    _revision++;
  }

  Future<void> release() async {
    await _subscription.cancel();
    await _events.close();
  }
}
