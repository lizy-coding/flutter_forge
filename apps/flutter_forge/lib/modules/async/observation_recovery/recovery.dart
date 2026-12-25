enum Evidence {
  snapshot('首尾快照'),
  counter('变化计数'),
  revision('内容修订'),
  restart('计数重置');

  const Evidence(this.label);
  final String label;
}

enum Verdict {
  valid('可沿用'),
  invalid('已失效'),
  unknown('证据不足');

  const Verdict(this.label);
  final String label;
}

// Only the source knows the history. Client decisions consume readings, not a
// scenario index, the UI step or the experiment port's local revision.
enum History {
  still('始终锁定，工件未换', 0, false),
  relocked('解锁 → 原件重新锁定', 2, false),
  replaced('解锁 → 换件 → 锁定', 2, true);

  const History(this.description, this.transitions, this.replacedPart);
  final String description;
  final int transitions;
  final bool replacedPart;

  Reading observe(Evidence evidence) => switch (evidence) {
    Evidence.snapshot => (epoch: 1, counter: null, revision: null),
    Evidence.counter => (
      epoch: 1,
      counter: baseline.counter + transitions,
      revision: null,
    ),
    Evidence.revision => (
      epoch: 1,
      counter: baseline.counter + transitions,
      revision: baseline.revision + (replacedPart ? 1 : 0),
    ),
    // A new source epoch can reuse numeric values.
    Evidence.restart => (
      epoch: 2,
      counter: baseline.counter,
      revision: baseline.revision,
    ),
  };
}

const baseline = (epoch: 1, counter: 10, revision: 7);
typedef Reading = ({int epoch, int? counter, int? revision});
typedef Assessment = ({bool? changed, Verdict preview});

Assessment assess(Reading reading) {
  if (reading.epoch != baseline.epoch) {
    return (changed: null, preview: Verdict.unknown);
  }
  final changes = reading.counter;
  final version = reading.revision;
  return (
    changed: changes == null || changes < baseline.counter
        ? null
        : changes > baseline.counter,
    preview: version == null || version < baseline.revision
        ? Verdict.unknown
        : version == baseline.revision
        ? Verdict.valid
        : Verdict.invalid,
  );
}

/// Continuous positive control only. A snapshot is not an edge. Report IDs
/// increase within this single uninterrupted, ordered observation.
class CaptureGate {
  int? _lastReport;
  bool? _locked;
  int _count = 0;
  int get count => _count;

  void observe({
    required bool locked,
    required int report,
    required bool allowed,
  }) {
    if (_lastReport != null && report <= _lastReport!) return;
    _lastReport = report;
    if (_locked == false && locked && allowed) _count++;
    _locked = locked;
  }
}
