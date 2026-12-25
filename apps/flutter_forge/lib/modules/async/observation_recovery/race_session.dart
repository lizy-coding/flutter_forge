import 'dart:math';

import 'package:forge_agent_core/forge_agent_core.dart';

import 'race.dart';

class RaceSession extends ExperimentPort {
  RaceSession({Random? random}) : this._(_RaceRound(random ?? Random()));
  RaceSession._(this._round)
    : super(
        ExperimentDescriptor('observation.race', {
          'reset': {},
          'sample': {'index': '0..1'},
          'evidence': {
            'kind': RaceEvidence.values.map((e) => e.name).join(' | '),
          },
          'answer': {'choice': 'push | reply | unverified'},
          'reveal': {},
        }),
        commit: _round.commit,
      );

  final _RaceRound _round;
  @override
  int get revision => _round.revision;
  int get index => _round.index;
  RaceEvidence get evidence => _round.evidence;
  RaceReadings get readings => _round.histories[index].observe(evidence);
  RaceDecision? get answer => _round.answer;
  RaceHistory? get revealed => _round.revealed ? _round.histories[index] : null;

  @override
  ExperimentSnapshot get snapshot {
    final pair = readings;
    final result = answer == null ? '等待判断' : compareSamples(pair).label;
    return ExperimentSnapshot(
      experimentId: descriptor.id,
      target: target,
      closed: closed,
      available: [
        if (!closed) ...[
          'reset',
          'sample',
          'evidence',
          'answer',
          if (answer != null && revealed == null) 'reveal',
        ],
      ],
      parameters: {'sample': index, 'evidence': evidence.name},
      observation: closed
          ? null
          : Observation(target, 'sampleOrder', {
              'push': pair.push.stamp?.label,
              'reply': pair.reply.stamp?.label,
              'summary': '样本 ${index + 1} · ${evidence.label} · $result',
            }),
    );
  }

  @override
  Rejection? validate(ExperimentAction action) {
    if (!snapshot.available.contains(action.name)) return Rejection.notReady;
    final index = action.args['index'];
    final valid = switch (action.name) {
      'sample' =>
        index is int && index >= 0 && index < RaceHistory.values.length,
      'evidence' => RaceEvidence.values.any(
        (e) => e.name == action.args['kind'],
      ),
      'answer' => RaceDecision.values.any(
        (e) => e.name == action.args['choice'],
      ),
      _ => true,
    };
    return valid ? null : Rejection.invalidArgs;
  }

  @override
  String observationSummary(Observation result) =>
      result.values['summary']! as String;
  @override
  String actionSummary(ExperimentAction action) => switch (action.name) {
    'sample' => '选择样本 ${index + 1}',
    'evidence' => '查看${evidence.label}',
    'answer' => '选择：${answer!.label}',
    'reveal' => '揭晓取样顺序',
    _ => '重新抽取样本',
  };
  @override
  bool resetsHistory(ExperimentAction action) => action.name == 'reset';
  @override
  bool get canStart => !closed && !running;
  @override
  List<DemoStep> get steps => [
    (name: 'sample', args: {'index': index}),
    for (final tier in [
      RaceEvidence.arrival,
      RaceEvidence.conflict,
      RaceEvidence.ordered,
    ]) ...[
      (name: 'evidence', args: {'kind': tier.name}),
      (name: 'answer', args: const {'choice': 'unverified'}),
    ],
    (name: 'reveal', args: const {}),
  ];
}

class _RaceRound {
  _RaceRound(this.random) {
    histories.shuffle(random);
  }
  final Random random;
  final histories = RaceHistory.values.toList();
  int index = 0;
  int revision = 0;
  RaceEvidence evidence = RaceEvidence.arrival;
  RaceDecision? answer;
  bool revealed = false;

  void commit(ExperimentAction action) {
    switch (action.name) {
      case 'reset':
      case 'sample':
      case 'evidence':
        if (action.name == 'reset') histories.shuffle(random);
        if (action.name != 'evidence') {
          index = action.args['index'] as int? ?? 0;
        }
        evidence = action.name == 'evidence'
            ? RaceEvidence.values.byName(action.args['kind']! as String)
            : RaceEvidence.arrival;
        answer = null;
        revealed = false;
      case 'answer':
        answer = RaceDecision.values.byName(action.args['choice']! as String);
      case 'reveal':
        revealed = true;
    }
    revision++;
  }
}
