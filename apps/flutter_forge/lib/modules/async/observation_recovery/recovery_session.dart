import 'dart:math';

import 'package:forge_agent_core/forge_agent_core.dart';

import 'recovery.dart';

class RecoverySession extends ExperimentPort {
  RecoverySession({Random? random}) : this._(_Round(random ?? Random()));

  RecoverySession._(this._round)
    : super(
        ExperimentDescriptor('observation.recovery', {
          'reset': {},
          'sample': {'index': '0..2'},
          'evidence': {'kind': 'snapshot | counter | revision | restart'},
          'answer': {'choice': 'valid | invalid | unknown'},
          'reveal': {},
          'control': {},
        }),
        commit: _round.commit,
      );

  final _Round _round;
  @override
  int get revision => _round.revision;
  int get index => _round.index;
  Evidence get evidence => _round.evidence;
  Reading get reading => _round.worlds[index].observe(evidence);
  Verdict? get answer => _round.answer;
  History? get revealed => _round.revealed ? _round.worlds[index] : null;
  int get controlStep => _round.controlStep;
  int get captures => _round.gate.count;
  String get summary {
    final evaluation = assess(reading);
    final change = switch (evaluation.changed) {
      true => '夹具有变化',
      false => '夹具无变化',
      null => '变化未知',
    };
    return '$change · 旧预览：${evaluation.preview.label}';
  }

  @override
  ExperimentSnapshot get snapshot => ExperimentSnapshot(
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
        if (controlStep < 3) 'control',
      ],
    ],
    parameters: {'sample': index, 'evidence': evidence.name},
    observation: closed
        ? null
        : Observation(target, 'clientEvidence', {
            'counter': reading.counter,
            'epoch': reading.epoch,
            'revision': reading.revision,
            'summary':
                '样本 ${index + 1} · ${evidence.label} · ${answer == null ? "等待判断" : summary} · 对照采集 $captures 次',
          }),
  );

  @override
  Rejection? validate(ExperimentAction action) {
    if (!snapshot.available.contains(action.name)) return Rejection.notReady;
    final index = action.args['index'];
    final valid = switch (action.name) {
      'sample' => index is int && index >= 0 && index < History.values.length,
      'evidence' => Evidence.values.any((e) => e.name == action.args['kind']),
      'answer' => Verdict.values.any((e) => e.name == action.args['choice']),
      _ => true,
    };
    return valid ? null : Rejection.invalidArgs;
  }

  @override
  String observationSummary(Observation result) =>
      result.values['summary']! as String;
  @override
  String actionSummary(ExperimentAction action) => switch (action.name) {
    'sample' => '切换样本',
    'evidence' => '查看${evidence.label}',
    'answer' => '选择：${answer!.label}',
    'reveal' => '揭晓历史',
    'control' => '连续观察 · 第 $controlStep 步',
    _ => '重新抽取样本',
  };
  @override
  bool resetsHistory(ExperimentAction action) => action.name == 'reset';
  @override
  bool get canStart => !closed && !running;

  @override
  List<DemoStep> get steps => [
    (name: 'sample', args: {'index': index}),
    for (final tier in Evidence.values) ...[
      (name: 'evidence', args: {'kind': tier.name}),
      (name: 'answer', args: const {'choice': 'unknown'}),
    ],
    (name: 'reveal', args: const {}),
  ];
}

class _Round {
  _Round(this.random) {
    worlds.shuffle(random);
  }
  final Random random;
  final worlds = History.values.toList();
  int revision = 0;
  int index = 0;
  Evidence evidence = Evidence.snapshot;
  Verdict? answer;
  bool revealed = false;
  int controlStep = 0;
  CaptureGate gate = CaptureGate();

  void commit(ExperimentAction action) {
    switch (action.name) {
      case 'reset':
      case 'sample':
        if (action.name == 'reset') worlds.shuffle(random);
        index = action.args['index'] as int? ?? 0;
        evidence = Evidence.snapshot;
        answer = null;
        revealed = false;
        controlStep = 0;
        gate = CaptureGate();
      case 'evidence':
        evidence = Evidence.values.byName(action.args['kind']! as String);
        answer = null;
        revealed = false;
      case 'answer':
        answer = Verdict.values.byName(action.args['choice']! as String);
      case 'reveal':
        revealed = true;
      case 'control':
        controlStep++;
        gate.observe(
          locked: controlStep != 1,
          report: min(controlStep, 2),
          allowed: true,
        );
    }
    revision++;
  }
}
