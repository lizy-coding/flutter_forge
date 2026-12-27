part of 'genui_session.dart';

/// Owns the demo, never the injected SurfaceController or its DataModel.
class ConstraintPort extends ExperimentPort {
  ConstraintPort._(this._session)
    : super(
        ExperimentDescriptor('layout.constraintSurface', {
          'setParameter': {
            'field': 'parentWidth | requestedWidth | tight',
            'value': 'finite 60..300 dp | bool',
          },
        }),
        commit: (action) => _session._writeParameter(
          action.args['field'] as String,
          action.args['value'],
        ),
        release: () async {
          _session._port = null;
          _session._pendingExplanation = null;
          if (_session.busy && _session._startedAttached) {
            _session.cancel();
          }
        },
      );

  final GenuiSession _session;
  @override
  int get revision => _session.revision;
  bool get _ready => !closed && !_session.disposed && _session.hasExperiment;
  @override
  bool get canStart =>
      _ready &&
      !running &&
      !_session.busy &&
      _session.isReplay &&
      _session.observationReady;

  @override
  ExperimentSnapshot get snapshot {
    final ready = _ready;
    return ExperimentSnapshot(
      experimentId: descriptor.id,
      target: target,
      closed: closed,
      available: [if (ready && !_session.busy) 'setParameter'],
      parameters: {
        if (ready)
          for (final key in initialExperiment.keys) key: _session.value(key),
      },
      observation: ready && _session.observationReady
          ? Observation(target, 'Flutter RenderBox.size after layout', {
              'actualWidth': _session.actualWidth,
              'actualHeight': _session.actualHeight,
            })
          : null,
    );
  }

  @override
  Rejection? validate(ExperimentAction action) {
    if (!_ready) return Rejection.notReady;
    if (_session.busy) return Rejection.busy;
    final field = action.args['field'];
    if (field is! String) return Rejection.invalidArgs;
    try {
      validateExperimentValue(field, action.args['value']);
      return null;
    } on FormatException {
      return Rejection.invalidArgs;
    }
  }

  @override
  String actionSummary(ExperimentAction action) =>
      switch (action.args['field']) {
        'tight' => _session.value('tight') == true ? '紧约束' : '松约束',
        'parentWidth' => '父宽 ${_dp(_session.value('parentWidth'))} dp',
        _ => '期望宽度 ${_dp(_session.value('requestedWidth'))} dp',
      };

  @override
  String observationSummary(Observation result) =>
      '实测 ${_dp(result.values['actualWidth'])} × ${_dp(result.values['actualHeight'])} dp';

  @override
  String sampleSummary(ExperimentSnapshot sample) {
    final input = sample.parameters;
    return '${input['tight'] == true ? '紧' : '松'} · 父宽 ${_dp(input['parentWidth'])}'
        ' · 期望 ${_dp(input['requestedWidth'])} dp\n'
        '${observationSummary(sample.observation!)}';
  }

  @override
  List<DemoStep> get steps => const [
    (name: 'setParameter', args: {'field': 'tight', 'value': false}),
    (name: 'setParameter', args: {'field': 'tight', 'value': true}),
  ];

  String _dp(Object? value) {
    final size = value as num;
    return size == size.round() ? size.toInt().toString() : size.toString();
  }

  String? comparison() {
    final pair = results;
    if (pair.length != 2) return null;
    final inputs = pair.first.parameters;
    final stale = pair.last.target != target ? '已过期 · ' : '';
    String width(ExperimentSnapshot sample) =>
        '${_dp(sample.observation!.values['actualWidth'])} dp（v${sample.target.revision}）';
    return '$stale父宽 ${_dp(inputs['parentWidth'])}，期望 ${_dp(inputs['requestedWidth'])} dp\n'
        '松约束 ${width(pair.first)} · 紧约束 ${width(pair.last)}';
  }
}
