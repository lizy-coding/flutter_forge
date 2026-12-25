import 'dart:async';

import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/learning/learning_scaffold.dart';
import '../../../shared/learning/demo_panel.dart';
import 'replay_scenario.dart';
import 'replay_session.dart';

class StreamEventReplayEntry extends StatefulWidget {
  const StreamEventReplayEntry({super.key});

  @override
  State<StreamEventReplayEntry> createState() => _StreamEventReplayEntryState();
}

class _StreamEventReplayEntryState extends State<StreamEventReplayEntry> {
  final _session = ReplaySession();

  void _step() => _session.dispatch(ExperimentAction(_session.target, 'step'));

  void _reset(ReplayScenario scenario) => _session.dispatch(
    ExperimentAction(_session.target, 'reset', {'scenario': scenario.name}),
  );

  @override
  void dispose() {
    unawaited(_session.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _session.events,
    builder: (context, _) => _lesson(context),
  );

  Widget _lesson(BuildContext context) {
    final values = _session.snapshot.observation!.values;
    final timeline = _session.timeline;
    final scenario = _session.scenario;
    final style = Theme.of(context).textTheme;
    final step = timeline.length;
    final finished = step == scenario.events.length;
    return LearningScaffold(
      title: 'Stream 进阶：异步状态与迟到事件',
      interactiveDemo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final scenario in ReplayScenario.values)
                ChoiceChip(
                  label: Text(scenario.title),
                  selected: scenario == _session.scenario,
                  onSelected: (selected) {
                    if (selected) _reset(scenario);
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(scenario.description),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                onPressed: finished ? null : _step,
                child: const Text('下一事件'),
              ),
              OutlinedButton(
                onPressed: step == 0 ? null : () => _reset(scenario),
                child: const Text('从头回放'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('当前状态', style: style.titleMedium),
          Text(
            '当前${scenario.generationLabel}：${values['generation'] ?? '未建立'}',
          ),
          Text('按到达顺序更新：${values['latestArrival'] ?? '等待结果'}'),
          Text('校验归属后更新：${values['currentResult'] ?? '等待结果'}'),
          DemoPanel(
            port: _session,
            button: '从头演示',
            progress: '演示中 · 事件 $step/${scenario.events.length}',
            hint: '从当前场景第一步开始，依次展示四个事件。手动操作即可接管。',
          ),
          const Divider(height: 24),
          Text(
            '事件时间线 $step/${scenario.events.length}',
            style: style.titleMedium,
          ),
          for (final (index, row) in timeline.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${index + 1}. ${row.event.source} · ${scenario.generationLabel} '
                '${row.event.generation} · ${row.event.label}\n${row.decision}',
              ),
            ),
        ],
      ),
      sections: const [
        LearningObjectives(
          objectives: [
            '在掌握 Stream 订阅机制的基础上，观察到达顺序和当前意图何时发生冲突。',
            '发起请求或建立连接时记录归属，收到结果时核对归属，再决定是否更新当前状态。',
            '取消订阅可以停止监听。已经跨过取消边界的异步工作，回写时仍需要核对身份。',
          ],
        ),
      ],
    );
  }
}
