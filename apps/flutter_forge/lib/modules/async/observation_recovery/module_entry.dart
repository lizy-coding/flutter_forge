import 'dart:async';

import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/learning/demo_panel.dart';
import '../../../shared/learning/learning_scaffold.dart';
import 'confirmation.dart';
import 'race_panel.dart';
import 'recovery.dart';
import 'recovery_session.dart';

class ObservationRecoveryEntry extends StatefulWidget {
  const ObservationRecoveryEntry({super.key});

  @override
  State<ObservationRecoveryEntry> createState() => _RecoveryState();
}

enum _Experiment { gap, race, confirmation }

class _RecoveryState extends State<ObservationRecoveryEntry> {
  _Experiment experiment = _Experiment.gap;

  @override
  Widget build(BuildContext context) => LearningScaffold(
    title: '观察中断后的状态恢复',
    interactiveDemo: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('E1 观察空窗'),
              selected: experiment == _Experiment.gap,
              onSelected: (_) => setState(() => experiment = _Experiment.gap),
            ),
            ChoiceChip(
              label: const Text('E2 查询与推送'),
              selected: experiment == _Experiment.race,
              onSelected: (_) => setState(() => experiment = _Experiment.race),
            ),
            ChoiceChip(
              label: const Text('E3 重连核对'),
              selected: experiment == _Experiment.confirmation,
              onSelected: (_) =>
                  setState(() => experiment = _Experiment.confirmation),
            ),
          ],
        ),
        const Divider(height: 24),
        switch (experiment) {
          _Experiment.gap => const _GapPanel(),
          _Experiment.race => const RacePanel(),
          _Experiment.confirmation => const _ConfirmationPanel(),
        },
      ],
    ),
    sections: experiment == _Experiment.confirmation
        ? const [
            LearningObjectives(
              objectives: ['分别核对连接代次、查询编号、任务和尝试编号。重连只恢复观察，不重复提交。'],
            ),
            ExerciseCard(
              task: '第六步停下来。如果这时重发任务，可能发生什么？',
              hint: '对照第七步。缺少完成凭据也可能是原来的任务已执行。',
            ),
          ]
        : experiment == _Experiment.race
        ? const [
            LearningObjectives(
              objectives: [
                '区分发起查询、源端取样和客户端接收这三个时刻。',
                '比较两段历史，解释为什么最后到达优先和推送优先都会误判。',
              ],
            ),
            CommonPitfalls(
              pitfalls: [
                '同一连接只能说明消息归属，不能证明取样顺序。',
                '本地回看版本不是源端修订号。不同来源或周期的数字不能直接比较。',
                '只能判断这两次取样谁更新，不保证此后没有新的变化。',
              ],
            ),
          ]
        : const [
            LearningObjectives(
              objectives: [
                '分清此刻的状态、空窗里的动作，以及旧预览是否仍然有效。',
                '分别检查三个样本：相同的首尾快照，能否得出不同结论？',
              ],
            ),
            CommonPitfalls(
              pitfalls: [
                '这里模拟取消订阅后重新监听，不是暂停一个能缓冲消息的订阅。',
                '夹具计数完整且同周期不回绕。内容修订覆盖所有影响预览的变化；版本只在同一来源和周期内可比。',
                '重新获取一张预览是新的操作，不是补做未观察到的锁定动作。',
              ],
            ),
          ],
  );
}

class _ConfirmationPanel extends StatefulWidget {
  const _ConfirmationPanel();
  @override
  State<_ConfirmationPanel> createState() => _ConfirmationPanelState();
}

class _ConfirmationPanelState extends State<_ConfirmationPanel> {
  var replay = ConfirmationReplay();
  @override
  Widget build(BuildContext context) {
    final round = replay;
    final client = round.client;
    final step = round.step;
    void apply(VoidCallback action) {
      if (mounted && identical(round, replay) && round.step == step) {
        setState(action);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('T7 #2 · 事件 ${replay.step}/${ConfirmationReplay.total}'),
        Text(
          '${client.status.label} · 提交 ${client.submissions} 次',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(replay.message),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton(
              onPressed: step == ConfirmationReplay.total
                  ? null
                  : () => apply(round.next),
              child: const Text('下一事件'),
            ),
            OutlinedButton(
              onPressed: () => apply(() => replay = ConfirmationReplay()),
              child: const Text('重新开始'),
            ),
          ],
        ),
      ],
    );
  }
}

class _GapPanel extends StatefulWidget {
  const _GapPanel();
  @override
  State<_GapPanel> createState() => _GapState();
}

class _GapState extends State<_GapPanel> {
  final session = RecoverySession();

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
    final reading = session.reading;
    final evidence = session.evidence;
    final step = session.controlStep;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('旧预览还能用吗？', style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text('虚拟工作台 · 连接没断，但你取消了监听。回来时夹具仍锁定。三个匿名样本各有一段不同的历史。'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < History.values.length; i++)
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('离开前\n已锁定', textAlign: TextAlign.center),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Icon(
                            Icons.visibility_off_outlined,
                            color: theme.colorScheme.primary,
                          ),
                          const Text('观察空窗', textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                    const Expanded(
                      child: Text('重订后\n已锁定', textAlign: TextAlign.center),
                    ),
                  ],
                ),
                const Divider(height: 24),
                Text('来源周期　${baseline.epoch} → ${reading.epoch}'),
                Text('夹具计数　${baseline.counter} → ${reading.counter ?? "未提供"}'),
                Text(
                  '内容修订　${baseline.revision} → ${reading.revision ?? "未提供"}',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('选择可见证据', style: theme.textTheme.titleSmall),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final tier in Evidence.values)
              ChoiceChip(
                label: Text(tier.label),
                selected: tier == evidence,
                onSelected: (_) => send('evidence', {'kind': tier.name}),
              ),
          ],
        ),
        Text(switch (evidence) {
          Evidence.snapshot => '只知道两次锁定状态。没有收到空窗内的事件。',
          Evidence.counter => '夹具每解锁或锁定一次，计数加一。计数不记录工件内容。',
          Evidence.revision => '所有影响预览的内容变化都会递增修订号。',
          Evidence.restart => '反例：数据源重启，计数与修订号可能重新使用。',
        }),
        const SizedBox(height: 16),
        Text('根据这些证据，你会怎样判断旧预览？', style: theme.textTheme.titleSmall),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final verdict in Verdict.values)
              ChoiceChip(
                label: Text(verdict.label),
                selected: session.answer == verdict,
                onSelected: (_) => send('answer', {'choice': verdict.name}),
              ),
          ],
        ),
        if (session.answer case final answer?) ...[
          const SizedBox(height: 8),
          Text(
            answer == assess(reading).preview ? '判断有依据' : '再看证据',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          Text(session.summary),
          Text(switch (evidence) {
            Evidence.snapshot => '快照不能证明期间是否换过工件。',
            Evidence.counter => '夹具计数只证明夹具动作。判断预览要核对内容版本。',
            Evidence.revision =>
              reading.revision == baseline.revision
                  ? '同周期内修订一致，旧预览仍对应当前内容。'
                  : '内容版本变化，旧预览已不再对应当前工件。',
            Evidence.restart => '周期不同，即使数字相等也不能确认内容一致。',
          }),
          if (session.revealed case final history?) ...[
            const Divider(height: 24),
            Text(
              '实际历史 · ${history.description}',
              style: theme.textTheme.titleSmall,
            ),
            Text(
              history.replacedPart
                  ? '只看锁定状态就沿用旧图，会展示错误工件。'
                  : '恢复时一律补采，会多做一次不必要的采集。',
            ),
            const Text('重订只读到快照，未触发采集。换一种证据再判断。'),
          ] else
            FilledButton(
              onPressed: () => send('reveal'),
              child: const Text('揭晓实际历史'),
            ),
        ],
        const Divider(height: 28),
        Text(
          '连续观察对照 · 采集 ${session.captures} 次',
          style: theme.textTheme.titleMedium,
        ),
        const Text('独立模拟：只有观察到解锁后再次锁定，且已授权，才采集一次。'),
        const SizedBox(height: 6),
        Text(
          const ['起点：锁定', '报告 1：已解锁', '报告 2：已锁定，触发采集', '重复报告 2：忽略，不补采'][step],
        ),
        if (step < 3)
          OutlinedButton(
            onPressed: () => send('control'),
            child: Text(const ['解锁', '再次锁定', '重复锁定报告'][step]),
          ),
        DemoPanel(
          port: session,
          button: '演示证据变化',
          hint: '用同一个样本逐项增加证据，始终选择“证据不足”，看看什么时候应该改变判断。手动操作可接管。',
        ),
      ],
    );
  }
}
