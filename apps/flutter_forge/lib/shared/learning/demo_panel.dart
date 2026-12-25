import 'dart:async';

import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:material_ui/material_ui.dart';

import 'observation_review.dart';

/// The lesson supplies the domain wording. Only whitelisted event summaries
/// are presented, never the agent payload or the raw machine snapshot.
class DemoPanel extends StatelessWidget {
  const DemoPanel({
    super.key,
    required this.port,
    required this.button,
    required this.hint,
    this.comparison,
    this.progress,
  });

  final ExperimentPort port;
  final String button;
  final String hint;
  final String? Function()? comparison;
  final String? progress;

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: port.events,
    builder: (context, _) {
      final status = switch (port.state) {
        DemoState.idle => '本地演示 · 未调用模型',
        DemoState.running =>
          progress ?? '演示中 · ${port.step}/${port.steps.length}',
        DemoState.stopped => '已停止 · 手动接管',
        DemoState.completed => '演示完成',
        DemoState.failed => '未完成 · 请检查实验状态',
        DemoState.timedOut => '观测超时 · 请手动重试',
      };
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('协作演示'),
        subtitle: Text(status),
        onExpansionChanged: (expanded) {
          if (!expanded) port.stopDemo();
        },
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        children: [
          Text(hint),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (port.running)
                FilledButton.tonal(
                  onPressed: port.stopDemo,
                  child: const Text('停止演示'),
                )
              else
                FilledButton.tonal(
                  onPressed: port.canStart
                      ? () => unawaited(port.startDemo())
                      : null,
                  child: Text(button),
                ),
            ],
          ),
          if (comparison?.call() case final String summary)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(summary),
            ),
          ObservationReview(port: port),
          if (port.trace.isNotEmpty) ...[
            const Divider(),
            Text('最近操作', style: Theme.of(context).textTheme.labelLarge),
            for (final event in port.trace.reversed.take(4))
              Text(
                '${_source(event.source)} · v${event.target.revision} · ${event.summary}',
              ),
          ],
        ],
      );
    },
  );

  String _source(EventSource source) => switch (source) {
    EventSource.demo => '演示',
    EventSource.user => '手动',
    EventSource.system => '系统',
  };
}
