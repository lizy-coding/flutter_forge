import 'package:forge_agent_core/forge_agent_core.dart';

import 'delivery.dart';

enum Phase {
  observe('观察'),
  plan('规划'),
  act('执行'),
  verify('验证');

  const Phase(this.label);
  final String label;
}

enum Signal { normal, staleRejected, missingAck, mismatch, manual }

/// Do not retain the board, user prompts, raw errors or session identities.
class BoardReading {
  BoardReading(ExperimentSnapshot snapshot)
    : revision = snapshot.target.revision,
      cell = snapshot.observation!.values['cell'] as int,
      mask = snapshot.observation!.values['mask'] as int,
      delivered = snapshot.observation!.values['delivered'] as bool,
      available = snapshot.available;

  final int revision, cell, mask;
  final bool delivered;
  final Set<String> available;

  String get position => coordinate(cell);
  String get status => delivered ? '已交付' : '待交付';
  String get roads => mask == 0
      ? '畅通'
      : [
          for (var i = 0; i < cells; i++)
            if (blocked(mask, i)) coordinate(i),
        ].join('、');
  String get tools => available.isEmpty
      ? '无'
      : available.map((name) => Tool.values.byName(name).label).join('、');

  Map<String, Object> toJson() => {
    'revision': revision,
    'cell': position,
    'mask': mask,
    'delivered': delivered,
    'available': available.toList(),
  };

  List<String> changesFrom(BoardReading other) => [
    if (other.revision != revision) '版本  v${other.revision} → v$revision',
    if (other.cell != cell) '位置  ${other.position} → $position',
    if (other.mask != mask) '封路  ${other.roads} → $roads',
    if (other.delivered != delivered) '交付  ${other.status} → $status',
    if (other.tools != tools) '工具  ${other.tools} → $tools',
  ];
}

class Entry {
  Entry({
    required this.run,
    required this.step,
    required this.phase,
    required this.summary,
    required this.before,
    required this.after,
    required this.micros,
    required this.signal,
    this.tool,
    this.receipt,
    this.expectedCell,
    Map<Tool, double> scores = const {},
  }) : scores = Map.unmodifiable(scores);

  final int run, step, micros;
  final Phase phase;
  final String summary;
  final BoardReading before, after;
  final Tool? tool;
  final ToolReceipt? receipt;
  final int? expectedCell;
  final Signal signal;
  final Map<Tool, double> scores;
  int get revision => after.revision;

  Map<String, Object> toJson() => {
    'run': run,
    'step': step,
    'phase': phase.name,
    'signal': signal.name,
    'summary': summary,
    'micros': micros,
    'before': before.toJson(),
    'after': after.toJson(),
    if (tool != null) 'tool': tool!.name,
    if (receipt != null) 'receipt': receipt!.name,
    if (expectedCell != null) 'expectedCell': coordinate(expectedCell!),
    if (scores.isNotEmpty)
      'scores': {for (final e in scores.entries) e.key.name: e.value},
  };
}
