import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:material_ui/material_ui.dart';

/// The parent rebuilds on port events. Version keys survive buffer eviction,
/// while a cleared or replaced session cannot resurrect a previous selection.
class ObservationReview extends StatefulWidget {
  const ObservationReview({super.key, required this.port});
  final ExperimentPort port;

  @override
  State<ObservationReview> createState() => _ObservationReviewState();
}

class _ObservationReviewState extends State<ObservationReview> {
  RevisionKey? _selected;
  RevisionKey? _baseline;

  @override
  Widget build(BuildContext context) {
    final samples = widget.port.samples;
    if (samples.isEmpty) return const SizedBox.shrink();
    final at = samples.indexWhere((s) => s.target == _selected);
    final index = at < 0 ? samples.length - 1 : at;
    final current = samples[index];
    final pinned = samples.indexWhere((s) => s.target == _baseline);
    final theme = Theme.of(context);
    Widget sample(String label, ExperimentSnapshot data) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label · v${data.target.revision}',
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          Text(widget.port.sampleSummary(data)),
        ],
      ),
    );

    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('观测回看 · ${index + 1}/${samples.length}'),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('单步查看本次会话的实测记录，最多保留 40 条。回看不会重新执行。'),
        const SizedBox(height: 8),
        if (pinned >= 0 && index != pinned) ...[
          sample('参照', samples[pinned]),
          const SizedBox(height: 8),
        ],
        sample(pinned == index ? '已设为参照' : '所选记录', current),
        Wrap(
          spacing: 4,
          children: [
            TextButton(
              onPressed: index == 0
                  ? null
                  : () => setState(() => _selected = samples[index - 1].target),
              child: const Text('上一步'),
            ),
            TextButton(
              onPressed: index + 1 == samples.length
                  ? null
                  : () => setState(() => _selected = samples[index + 1].target),
              child: const Text('下一步'),
            ),
            TextButton(
              onPressed: () => setState(
                () => _baseline = pinned == index ? null : current.target,
              ),
              child: Text(pinned == index ? '取消参照' : '设为参照'),
            ),
            TextButton(
              onPressed: at < 0 ? null : () => setState(() => _selected = null),
              child: const Text('跟随最新'),
            ),
          ],
        ),
      ],
    );
  }
}
