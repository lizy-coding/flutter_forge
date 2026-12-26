import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'agent_session.dart';
import 'delivery.dart';

Future<void> copyReport(BuildContext context, Map<String, Object> data) async {
  String message;
  try {
    await Clipboard.setData(ClipboardData(text: jsonEncode(data)));
    message = '已复制 JSON';
  } on PlatformException {
    message = '无法访问剪贴板，请检查权限';
  } on MissingPluginException {
    message = '当前平台未提供剪贴板';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

/// The inspector receives only snapshots, never the session's action port.
class TracePanel extends StatefulWidget {
  const TracePanel({
    super.key,
    required this.entries,
    required this.scenario,
    required this.lane,
  });
  final List<Entry> entries;
  final Scenario scenario;
  final Lane lane;
  @override
  State<TracePanel> createState() => _TracePanelState();
}

class _TracePanelState extends State<TracePanel> {
  int? _selected;
  Entry? _baseline;

  @override
  Widget build(BuildContext context) {
    final rows = widget.entries;
    if (rows.isEmpty) return const SizedBox.shrink();
    final selected = rows.indexWhere((e) => e.step == _selected);
    final index = selected < 0 ? rows.length - 1 : selected;
    final row = rows[index];
    final baseline = _baseline;
    final changes = row.after.changesFrom(baseline?.after ?? row.before);
    final colors = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    void jump(Entry? step) => setState(() => _selected = step?.step);
    final faults = rows.where(
      (e) => e.signal != Signal.normal && e.signal != Signal.manual,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '第 ${row.run} 轮 · ${widget.scenario.title} · ${widget.lane.label}',
          style: styles.titleSmall,
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: '上一条轨迹',
              icon: const Icon(Icons.chevron_left),
              onPressed: index > 0 ? () => jump(rows[index - 1]) : null,
            ),
            Text('步骤 ${row.step} / ${rows.last.step}'),
            IconButton(
              tooltip: '下一条轨迹',
              icon: const Icon(Icons.chevron_right),
              onPressed: index + 1 < rows.length
                  ? () => jump(rows[index + 1])
                  : null,
            ),
            TextButton(
              onPressed: selected < 0 ? null : () => jump(null),
              child: const Text('跟随末步'),
            ),
            if (faults.isNotEmpty)
              TextButton(
                onPressed: () => jump(faults.first),
                child: const Text('定位异常'),
              ),
          ],
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${row.phase.label} · v${row.revision} · ${row.micros} μs',
                  style: styles.labelLarge?.copyWith(color: colors.primary),
                ),
                const SizedBox(height: 6),
                Text(row.summary, style: styles.titleMedium),
                if (row.scores.isNotEmpty)
                  Text(
                    '预计回报  ${row.scores.entries.map((e) => "${e.key.label} ${e.value.toStringAsFixed(2)}").join("  ")}',
                  ),
                if (row.tool != null) Text('指令  ${row.tool!.name}()'),
                if (row.expectedCell != null)
                  Text(
                    '预期 ${coordinate(row.expectedCell!)} · 实测 ${row.after.position}',
                  ),
                Text(
                  '位置 ${row.after.position} · ${row.after.status} · 封路 ${row.after.roads}',
                ),
                Text('可用工具  ${row.after.tools}'),
                const Divider(height: 22),
                Text(
                  baseline == null ? '本步变化' : '与步骤 ${baseline.step} 对比',
                  style: styles.labelLarge,
                ),
                Text(changes.isEmpty ? '状态未变化' : changes.join('\n')),
              ],
            ),
          ),
        ),
        Wrap(
          children: [
            TextButton.icon(
              icon: const Icon(Icons.push_pin_outlined),
              onPressed: () =>
                  setState(() => _baseline = baseline == null ? row : null),
              label: Text(baseline == null ? '固定此步' : '取消固定'),
            ),
            TextButton.icon(
              icon: const Icon(Icons.copy_outlined),
              onPressed: () => copyReport(context, {
                'schema': 'forge.agent.trace.v1',
                'lane': widget.lane.name,
                'scenario': widget.scenario.name,
                'policy': TablePolicy.version,
                'trace': rows.map((e) => e.toJson()).toList(),
              }),
              label: const Text('复制轨迹 JSON'),
            ),
          ],
        ),
        const Text('回看只读取快照。固定一步后可前后切换，对比位置、道路、交付和可用工具。'),
      ],
    );
  }
}
