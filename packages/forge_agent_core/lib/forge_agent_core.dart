import 'dart:async';

part 'src/experiment_port.dart';

typedef RevisionKey = ({Object sessionId, int revision});
typedef Fields = Map<String, Object?>;

/// The local contract only accepts flat scalar values. In particular it never
/// hands a listener an SDK data model, mutable component tree or transport.
Fields _freeze(Fields values) {
  for (final value in values.values) {
    if (value != null &&
        value is! String &&
        value is! bool &&
        !(value is num && value.isFinite)) {
      throw ArgumentError('Expected finite scalars');
    }
  }
  return Map.unmodifiable(values);
}

class ExperimentDescriptor {
  ExperimentDescriptor(this.id, Map<String, Map<String, String>> actions)
    : actions = Map.unmodifiable(
        actions.map(
          (key, value) =>
              MapEntry(key, Map<String, String>.unmodifiable(value)),
        ),
      );
  final String id;
  final Map<String, Map<String, String>> actions;
  int get version => 1;
}

class ExperimentAction {
  ExperimentAction(this.target, this.name, [Fields args = const {}])
    : args = Map.unmodifiable(args);
  final Object actionId = Object();
  final RevisionKey target;
  final String name;
  final Fields args;
}

enum ActionStatus { applied, unchanged, rejected }

enum Rejection {
  closed,
  wrongSession,
  cancelled,
  staleRevision,
  busy,
  notReady,
  unknownAction,
  invalidArgs,
  finished,
}

typedef ActionReceipt = ({
  Object actionId,
  RevisionKey target,
  ActionStatus status,
  Rejection? error,
});

enum ObservationResult { observed, superseded, timedOut, cancelled, closed }

enum DemoState { idle, running, stopped, completed, failed, timedOut }

enum EventSource { user, demo, system }

enum EventKind {
  progress,
  action,
  observed,
  started,
  stopped,
  completed,
  failed,
  timedOut,
}

typedef ExperimentEvent = ({
  int seq,
  EventSource source,
  EventKind kind,
  RevisionKey target,
  Object? actionId,
  int? runId,
  String summary,
});

class Observation {
  Observation(this.target, this.source, Fields values)
    : values = _freeze(values);
  final RevisionKey target;
  final String source;
  final Fields values;
}

class ExperimentSnapshot {
  ExperimentSnapshot({
    required this.experimentId,
    required this.target,
    required this.closed,
    required Iterable<String> available,
    required Fields parameters,
    required this.observation,
  }) : available = Set.unmodifiable(available),
       parameters = _freeze(parameters) {
    if (observation != null && observation!.target != target) {
      throw ArgumentError('Observation belongs to a different revision');
    }
  }
  final String experimentId;
  final RevisionKey target;
  final bool closed;
  final Set<String> available;
  final Fields parameters;
  final Observation? observation;
}

/// Only trusted module code constructs steps. Captions are local constants,
/// never prompts, command arguments or server responses.
typedef DemoStep = ({String name, Fields args});
