import 'package:material_ui/material_ui.dart';

import 'agent_session.dart';
import 'assessment.dart';
import 'delivery.dart';
import 'trace_panel.dart';

/// Standalone and step-through trials must not bias automatic comparisons.
class Score {
  Score(List<Trial> history, Scenario scene, Lane lane)
    : rows = history
          .where((t) => t.scenario == scene && t.lane == lane && t.benchmark)
          .toList();
  final List<Trial> rows;
  int count(Outcome outcome) => rows.where((r) => r.outcome == outcome).length;
  int get unsupported => count(Outcome.unavailable);
  int get attempts => rows.length - unsupported;
  int get passed => count(Outcome.success);
  int get takeovers => count(Outcome.takeover);
  int get failures => attempts - passed - takeovers;
  String get rate =>
      attempts == 0 ? '—' : '${(100 * passed / attempts).toStringAsFixed(0)}%';
  double get meanMs => attempts == 0
      ? 0
      : rows
                .where((r) => r.outcome != Outcome.unavailable)
                .fold<int>(0, (sum, r) => sum + r.micros) /
            1000 /
            attempts;
}

class LabScoreboard extends StatelessWidget {
  const LabScoreboard({super.key, required this.session});
  final AgentSession session;
  @override
  Widget build(BuildContext context) {
    final history = session.history;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (session.assessment.isNotEmpty) _AssessmentPanel(session: session),
        const Divider(height: 24),
        Text(
          '三路评测 · ${session.scenario.title}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          '每路从 A2 开始，最多 ${session.maxCalls} 次动作尝试、${session.budget.inSeconds} 秒。统计三路对照和自动评测中已结束的轮次，保留最近 36 次运行。',
        ),
        for (final lane in Lane.values)
          _LaneResult(
            lane: lane,
            score: Score(history, session.scenario, lane),
          ),
        const SizedBox(height: 6),
        const Text(
          '失败、超时和接管计入分母，不支持项单列。用时只计执行循环，排除演示停顿。工具调用次数反映操作成本，外部请求与付费令牌均为 0。',
        ),
        const Text('语义路径调用本页挂载控件的语义回调，不读取屏幕。系统级辅助功能和视觉操作未接入。'),
        if (history.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('运行记录'),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final trial in history.reversed)
                _TrialDetails(trial: trial, session: session),
              TextButton(
                onPressed: session.active ? null : session.clearScores,
                child: const Text('清空评测记录'),
              ),
            ],
          ),
      ],
    );
  }
}

class _AssessmentPanel extends StatelessWidget {
  const _AssessmentPanel({required this.session});
  final AgentSession session;

  @override
  Widget build(BuildContext context) {
    final rows = session.assessment;
    final summary = assessmentSummary(rows);
    final state = session.evaluating
        ? '进行中'
        : rows.length != AgentSession.caseCount ||
              rows.last.outcome == Outcome.takeover
        ? '已中断'
        : summary['passed'] == true
        ? '全部符合预期'
        : '存在偏差';
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('自动评测 · $state'),
      subtitle: Text(
        '符合预期 ${summary["matched"]}/${summary["planned"]} · 实际交付 ${summary["deliveries"]} · 误报成功 ${summary["falseSuccesses"]}',
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('每个场景依次运行三条路径。识别不可达或拒绝异常动作也可以符合预期。展开查看预期、实测与调用次数。'),
        Text(
          '尝试 ${summary["attempts"]} · 调用 ${summary["calls"]} · 超时 ${summary["timeouts"]} · 接管 ${summary["takeovers"]}',
        ),
        Text(
          '回执丢失 ${summary["missingAck"]} · 旧计划拦截 ${summary["staleRejected"]} · 结果不符 ${summary["mismatch"]}',
        ),
        for (final trial in rows)
          _TrialDetails(trial: trial, session: session, assessment: true),
        TextButton.icon(
          onPressed: () => copyReport(context, assessmentReport(rows)),
          icon: const Icon(Icons.copy_outlined),
          label: const Text('复制评测 JSON'),
        ),
      ],
    );
  }
}

class _TrialDetails extends StatelessWidget {
  const _TrialDetails({
    required this.trial,
    required this.session,
    this.assessment = false,
  });
  final Trial trial;
  final AgentSession session;
  final bool assessment;

  @override
  Widget build(BuildContext context) {
    final expected = expectedFor(trial.scenario, trial.lane);
    final tag = assessment
        ? (matchesExpectation(trial) ? '符合' : '偏差')
        : trial.benchmark
        ? '对照'
        : '练习';
    return ExpansionTile(
      key: ValueKey(trial.trace.first.run),
      tilePadding: EdgeInsets.zero,
      title: Text('$tag · ${trial.scenario.title} · ${trial.lane.label}'),
      subtitle: Text(
        '${trial.outcome.label} · 尝试 ${trial.attempts} · 调用 ${trial.calls} · ${(trial.micros / 1000).toStringAsFixed(2)} ms',
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (assessment)
          Text(
            '预期 ${expected.outcome.label} · ${expected.calls} 次调用 · ${coordinate(expected.cell)}',
          ),
        Text(trial.reason),
        TracePanel(
          entries: trial.trace,
          scenario: trial.scenario,
          lane: trial.lane,
        ),
        OutlinedButton(
          onPressed: session.active
              ? null
              : () {
                  session.select(scenario: trial.scenario, lane: trial.lane);
                  session.run();
                },
          child: const Text('按此配置重新运行'),
        ),
      ],
    );
  }
}

class _LaneResult extends StatelessWidget {
  const _LaneResult({required this.lane, required this.score});
  final Lane lane;
  final Score score;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = score.rows.lastOrNull;
    return Semantics(
      container: true,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(lane.label, style: theme.textTheme.titleSmall),
                if (last != null)
                  Text(
                    score.attempts == 0
                        ? '无可评测记录'
                        : '成功 ${score.passed}/${score.attempts} · ${score.rate}',
                  ),
              ],
            ),
            if (last == null)
              const Text('尚无对照记录')
            else ...[
              Text(
                '最近 · ${last.outcome.label} · 尝试 ${last.attempts} · 调用 ${last.calls} · ${last.reason}',
              ),
              Text(
                '失败 ${score.failures} · 接管 ${score.takeovers} · 不支持 ${score.unsupported}'
                '${score.attempts == 0 ? '' : ' · 平均 ${score.meanMs.toStringAsFixed(2)} ms'}',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
