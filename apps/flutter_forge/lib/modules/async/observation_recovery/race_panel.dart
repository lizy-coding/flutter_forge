import 'dart:async';

import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/learning/demo_panel.dart';
import 'race.dart';
import 'race_session.dart';

class RacePanel extends StatefulWidget {
  const RacePanel({super.key});
  @override
  State<RacePanel> createState() => _RacePanelState();
}

class _RacePanelState extends State<RacePanel> {
  final session = RaceSession();

  void send(String name, [Fields args = const {}]) {
    session.dispatch(ExperimentAction(session.target, name, args));
  }

  @override
  void dispose() {
    unawaited(session.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: session.events,
    builder: (context, _) => _workbench(context),
  );

  Widget _workbench(BuildContext context) {
    final theme = Theme.of(context);
    final pair = session.readings;
    final result = compareSamples(pair);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('后到的回复一定更新吗？', style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text('同一连接，先发起查询。两个样本收到的状态和顺序完全一样，源端的取样顺序却相反。'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < RaceHistory.values.length; i++)
              ChoiceChip(
                label: Text('样本 ${i + 1}'),
                selected: session.index == i,
                onSelected: (_) => send('sample', {'index': i}),
              ),
            TextButton(
              onPressed: () => send('reset'),
              child: const Text('重新抽取'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('客户端接收顺序', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                _arrival('1', '实时推送', pair.push, theme),
                const Divider(height: 22),
                _arrival('2', '查询回复', pair.reply, theme),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text('切换版本证据', style: theme.textTheme.titleSmall),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final tier in RaceEvidence.values)
              ChoiceChip(
                label: Text(tier.label),
                selected: tier == session.evidence,
                onSelected: (_) => send('evidence', {'kind': tier.name}),
              ),
          ],
        ),
        Text(session.evidence.note),
        const SizedBox(height: 16),
        Text('哪条消息代表更晚的取样？', style: theme.textTheme.titleSmall),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final choice in RaceDecision.values)
              ChoiceChip(
                label: Text(choice.label),
                selected: choice == session.answer,
                onSelected: (_) => send('answer', {'choice': choice.name}),
              ),
          ],
        ),
        if (session.answer case final answer?) ...[
          const SizedBox(height: 8),
          Text(
            '${answer == result ? "判断有依据" : "再看证据"} · ${result.label}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          Text(switch (result) {
            RaceDecision.push => '推送修订更高，查询回复虽然后到，却是旧的锁定快照。',
            RaceDecision.reply => '回复修订更高，查询在解锁推送之后才取样。',
            RaceDecision.unverified => '无法可靠排序。保留冲突，向可信来源核实，不能凭接收顺序覆盖。',
          }),
          if (session.revealed case final truth?) ...[
            const Divider(height: 24),
            Text(
              '源端历史 · ${truth.latest.label}',
              style: theme.textTheme.titleMedium,
            ),
            Text(truth.description),
            const SizedBox(height: 8),
            Text(
              '最后到达优先 → 锁定 · ${truth.latest == RaceDecision.reply ? "命中" : "误判"}',
            ),
            Text(
              '推送优先 → 解锁 · ${truth.latest == RaceDecision.push ? "命中" : "误判"}',
            ),
            const Text('切到另一个样本，两种固定策略的结果会反过来。猜中不等于有依据。'),
          ] else
            FilledButton(
              onPressed: () => send('reveal'),
              child: const Text('揭晓取样顺序'),
            ),
        ],
        const Divider(height: 28),
        DemoPanel(
          port: session,
          button: '演示版本对照',
          hint: '同一样本始终选“待核实”。对比无版本、同版冲突和同域修订，观察何时可以排序。',
        ),
      ],
    );
  }

  Widget _arrival(
    String number,
    String source,
    Sample sample,
    ThemeData theme,
  ) => Row(
    children: [
      CircleAvatar(radius: 15, child: Text(number)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$source · ${sample.locked ? "锁定" : "解锁"}',
              style: theme.textTheme.titleMedium,
            ),
            Text(sample.stamp?.label ?? '未提供版本'),
          ],
        ),
      ),
    ],
  );
}
