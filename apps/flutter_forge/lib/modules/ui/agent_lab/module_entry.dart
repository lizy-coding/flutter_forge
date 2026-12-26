import 'dart:async';

import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import 'package:flutter_forge_app/shared/learning/observation_review.dart';
import 'package:material_ui/material_ui.dart';

import 'agent_session.dart';
import 'delivery.dart';
import 'evaluation.dart';
import 'trace_panel.dart';

class AgentLabEntry extends StatefulWidget {
  const AgentLabEntry({super.key});
  @override
  State<AgentLabEntry> createState() => _AgentLabEntryState();
}

class _AgentLabEntryState extends State<AgentLabEntry> {
  final _buttons = {for (final tool in Tool.values) tool: GlobalKey()};
  late final session = AgentSession(semanticInvoke: _invoke);
  ({Tool tool, void Function() grant})? _intent;

  // Invoke only the exact semantic callback currently mounted by this lesson.
  // No OS accessibility service, screen capture, coordinates or input injection.
  void _invoke(Tool tool, void Function() grant) {
    if (!mounted || _intent != null) return;
    final matches = _buttons.values
        .map((k) => k.currentWidget)
        .whereType<Semantics>()
        .where(
          (s) =>
              s.properties.label == tool.semanticLabel &&
              s.properties.enabled == true,
        );
    if (matches.length != 1) return;
    final tap = matches.single.properties.onTap;
    if (tap == null) return;
    _intent = (tool: tool, grant: grant);
    try {
      tap();
    } finally {
      _intent = null;
    }
  }

  void _press(Tool tool) {
    final pending = _intent;
    if (pending == null) {
      session.manual(tool);
    } else if (pending.tool == tool &&
        session.active &&
        session.lane == Lane.semantics) {
      pending.grant();
    }
  }

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (context, _) => LearningScaffold(
      title: 'Agent 决策实验室',
      interactiveDemo: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Controls(session: session),
          const Divider(height: 28),
          LayoutBuilder(
            builder: (context, box) {
              final live = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _MapView(board: session.board),
                  const SizedBox(height: 10),
                  Text(
                    '手动操作 · 点击任一可用指令即可接管',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final tool in Tool.values) _button(tool)],
                  ),
                ],
              );
              final trace = _Trace(session: session);
              if (box.maxWidth < 760) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [live, const Divider(height: 28), trace],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: live),
                  const SizedBox(width: 24),
                  Expanded(child: trace),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          if (session.log.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              key: ValueKey(session.board),
              title: const Text('执行轨迹与状态差异'),
              children: [
                TracePanel(
                  entries: session.log,
                  scenario: session.scenario,
                  lane: session.lane,
                ),
              ],
            ),
          LabScoreboard(session: session),
          ObservationReview(key: ObjectKey(session.board), port: session.board),
        ],
      ),
      sections: const [
        LearningObjectives(
          objectives: [
            '观察、规划、执行、验证构成一次循环。抵达 E2 后还要调用交付工具，验证实际状态。',
            '先试直达，再选临时封路。对比脚本遇阻、模型绕行和页面按钮调用。',
            '工具受到当前地图和会话版本约束。手动接管会使尚未执行的步骤失效。',
            '回执、实际位置和交付状态要分别检查。对照回执丢失与结果不符，观察何时继续、何时停止。',
          ],
        ),
        ConceptChips(concepts: ['Agent Loop', '工具调用', 'Q 值迭代', '人工接管', '评测']),
        CodeSnippetCard(
          title: '本地策略如何选择方向',
          code:
              'Q(s, move) = -1 + 0.95 × V(next)\nQ(E2, deliver) = 10\nV(s) = max Q(s, action)',
          explanation:
              'Q-table v1 在当前可见地图上做 15 轮价值迭代。每移动一格扣 1 分，成功交付得 10 分。决策依据是各方向的预计回报，无需大语言模型或网络。',
        ),
        ExerciseCard(task: '在完全阻断场景运行三路对照。比较“脚本调用不可用工具”和“模型找不到可达路径”两类失败。'),
      ],
    ),
  );

  Widget _button(Tool tool) {
    final enabled = session.board.allows(tool);
    final target = session.board.target;
    void press() {
      if (mounted && session.board.target == target) _press(tool);
    }

    return Semantics(
      key: _buttons[tool],
      label: tool.semanticLabel,
      container: true,
      excludeSemantics: true,
      button: true,
      enabled: enabled,
      onTap: enabled ? press : null,
      child: OutlinedButton(
        key: ValueKey('tool-${tool.name}'),
        onPressed: enabled ? press : null,
        child: Text(tool.label),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.session});
  final AgentSession session;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = session.active;
    // A queued click can arrive after reset or after the next trial starts.
    final board = session.board;
    bool current() => identical(board, session.board) && !board.closed;
    VoidCallback forBoard(VoidCallback action) => () {
      if (current()) action();
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('仓库配送 · 离线模拟', style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text('将包裹从 A2 送到 E2，再确认交付。每次新运行都从 A2 开始。'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final scene in Scenario.values)
              ChoiceChip(
                label: Text(scene.title),
                selected: session.scenario == scene,
                onSelected: active
                    ? null
                    : (yes) {
                        if (yes && current()) session.select(scenario: scene);
                      },
              ),
          ],
        ),
        Text(session.scenario.hint),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final lane in Lane.values)
              ChoiceChip(
                label: Text(lane.label),
                selected: session.lane == lane,
                onSelected: active
                    ? null
                    : (yes) {
                        if (yes && current()) session.select(lane: lane);
                      },
              ),
          ],
        ),
        Text(session.lane.description),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (!active) ...[
              FilledButton.icon(
                onPressed: forBoard(session.run),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('自动运行'),
              ),
              OutlinedButton(
                onPressed: forBoard(() => session.run(compare: true)),
                child: const Text('三路对照'),
              ),
              OutlinedButton.icon(
                onPressed: forBoard(session.evaluate),
                icon: const Icon(Icons.fact_check_outlined),
                label: Text('自动评测 · ${AgentSession.caseCount} 项'),
              ),
            ],
            if (!session.auto)
              OutlinedButton(
                onPressed: session.busy
                    ? null
                    : forBoard(() => unawaited(session.step())),
                child: const Text('单步执行'),
              ),
            if (active)
              FilledButton.tonal(
                onPressed: forBoard(session.takeOver),
                child: Text(
                  session.evaluating
                      ? '停止评测'
                      : session.comparing
                      ? '停止对照'
                      : '手动接管',
                ),
              ),
            TextButton(
              onPressed: forBoard(session.reset),
              child: const Text('重置地图'),
            ),
          ],
        ),
        if (session.evaluating) ...[
          Text(
            '已完成 ${session.assessment.length}/${AgentSession.caseCount} · ${session.scenario.title} · ${session.lane.label}',
          ),
          LinearProgressIndicator(
            value: session.assessment.length / AgentSession.caseCount,
          ),
        ],
      ],
    );
  }
}

class _MapView extends StatelessWidget {
  const _MapView({required this.board});
  final DeliveryBoard board;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final trail =
        board.samples.map((s) => s.observation!.values['cell']).toSet()
          ..add(start);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '当前位置 ${coordinate(board.cell)} · ${board.delivered ? '已交付' : '待交付'}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (var row = 0; row < 3; row++)
          Row(
            children: [
              for (var col = 0; col < columns; col++)
                Expanded(
                  child: _tile(context, row * columns + col, trail, colors),
                ),
            ],
          ),
        const SizedBox(height: 6),
        const Text('包裹为当前位置，旗帜为终点，叉号为封路。'),
      ],
    );
  }

  Widget _tile(
    BuildContext context,
    int index,
    Set<Object?> trail,
    ColorScheme colors,
  ) {
    final here = board.cell == index;
    final wall = blocked(board.mask, index);
    final icon = here
        ? (board.delivered ? Icons.check_rounded : Icons.inventory_2_outlined)
        : wall
        ? Icons.close_rounded
        : index == goal
        ? Icons.flag_outlined
        : trail.contains(index)
        ? Icons.circle
        : null;
    final background = here
        ? colors.primary
        : wall
        ? colors.errorContainer
        : index == goal
        ? colors.tertiaryContainer
        : colors.surfaceContainerHigh;
    final foreground = here
        ? colors.onPrimary
        : wall
        ? colors.onErrorContainer
        : index == goal
        ? colors.onTertiaryContainer
        : colors.onSurfaceVariant;
    final name = coordinate(index);
    return Semantics(
      label:
          '$name${here ? ' 包裹' : ''}${wall ? ' 封路' : ''}${index == goal ? ' 终点' : ''}',
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            SizedBox(
              height: 24,
              child: Icon(
                icon,
                size: icon == Icons.circle ? 7 : 20,
                color: foreground,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                name,
                style: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Trace extends StatelessWidget {
  const _Trace({required this.session});
  final AgentSession session;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = session.board.snapshot;
    final title = session.active
        ? '下一阶段 · ${session.phase.label}'
        : session.outcome?.label ??
              (session.board.revision > 0 ? '手动模式' : '待运行');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$title · 尝试 ${session.attempts}/${session.maxCalls} · 调用 ${session.calls}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final phase in Phase.values)
              Chip(
                label: Text(phase.label),
                backgroundColor: session.active && phase == session.phase
                    ? theme.colorScheme.primaryContainer
                    : null,
              ),
          ],
        ),
        Text(session.reason),
        const SizedBox(height: 8),
        Text(
          '工具发现 · v${snapshot.target.revision}',
          style: theme.textTheme.titleSmall,
        ),
        Text(
          snapshot.available.isEmpty ? '无可用动作' : snapshot.available.join('   '),
        ),
        if (session.active && session.phase == Phase.act)
          Text('计划调用 ${session.proposal?.name}()'),
        const Divider(height: 20),
        Text('最近步骤', style: theme.textTheme.titleSmall),
        if (session.log.isEmpty) const Text('点击单步执行，逐阶段查看输入与结果。'),
        for (final entry in session.log.reversed.take(5))
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              '${entry.phase.label} · v${entry.revision}   ${entry.summary}',
            ),
          ),
      ],
    );
  }
}
