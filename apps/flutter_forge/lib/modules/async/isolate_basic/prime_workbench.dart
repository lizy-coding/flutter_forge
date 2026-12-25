import 'dart:async';

import 'package:flutter_forge_app/shared/learning/observation_review.dart';
import 'package:forge_agent_core/forge_agent_core.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'prime_job.dart';
import 'prime_session.dart';

class PrimeWorkbench extends StatefulWidget {
  const PrimeWorkbench({super.key, this.only, this.spawn});
  final ComputeMode? only;
  final WorkerSpawn? spawn;

  @override
  State<PrimeWorkbench> createState() => _PrimeWorkbenchState();
}

class _PrimeWorkbenchState extends State<PrimeWorkbench> {
  late final session = PrimeSession(spawn: widget.spawn);
  int taps = 0;

  @override
  void dispose() {
    unawaited(session.close());
    super.dispose();
  }

  void _start(ComputeMode mode) {
    session.run(mode, limit: session.limit, rounds: session.rounds);
  }

  void _open(ComputeMode mode) {
    session.cancel();
    final route = mode == ComputeMode.main ? 'without-isolate' : 'with-isolate';
    unawaited(context.push('/isolate-basic/$route'));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: session.events,
    builder: (context, _) {
      final only = widget.only;
      final scheme = Theme.of(context).colorScheme;
      final style = Theme.of(context).textTheme;
      final active = session.active;
      final hasResult = ComputeMode.values.any(
        (mode) => session.lastSuccess(mode) != null,
      );
      final status = switch (session.status) {
        TrialStatus.idle => '等待开始',
        TrialStatus.running => '${session.mode.label} · 计算中...',
        TrialStatus.complete =>
          session.interrupted ? '已停止对照，保留首组结果' : '${session.mode.label} · 计算完成',
        TrialStatus.cancelled => '已取消 · 可按原参数重跑',
        TrialStatus.failed => '发生错误: ${session.error}',
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            only == null ? '同一组数据，两种执行方式' : only.label,
            style: style.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            only == null
                ? '逐轮统计上限以内的素数。先在主 Isolate 运行，再启动独立 Isolate。也可以单独重跑一组。'
                : only == ComputeMode.main
                ? '计算期间界面可能短暂停顿。每轮结束后可处理输入和取消。'
                : '使用 Isolate.spawn 启动独立计算，通过端口回传进度。',
          ),
          const SizedBox(height: 14),
          if (only == null) ...[
            _options(
              '每轮上限',
              limits,
              session.limit,
              (n) => session.configure(n, session.rounds),
            ),
            _options(
              '重复轮数',
              repetitions,
              session.rounds,
              (n) => session.configure(session.limit, n),
            ),
            const SizedBox(height: 8),
          ] else
            Text('上限 ${session.limit} · ${session.rounds} 轮'),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (active)
                FilledButton.icon(
                  onPressed: session.cancel,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('取消计算'),
                )
              else if (only == null)
                FilledButton.icon(
                  onPressed: () => unawaited(session.startDemo()),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(!hasResult ? '运行对照' : '重跑对照'),
                )
              else
                ElevatedButton(
                  onPressed: () => _start(only),
                  child: const Text('开始计算'),
                ),
              if (!active && only == null)
                for (final lane in ComputeMode.values)
                  OutlinedButton(
                    onPressed: () => _start(lane),
                    child: Text(
                      lane == ComputeMode.main ? '单跑主 Isolate' : '单跑独立 Isolate',
                    ),
                  ),
              if (!active && session.status == TrialStatus.failed)
                TextButton(
                  onPressed: () => _start(session.mode),
                  child: const Text('重试本组'),
                ),
              if (!active && session.samples.isNotEmpty)
                TextButton(onPressed: session.reset, child: const Text('清空记录')),
            ],
          ),
          const SizedBox(height: 14),
          LinearProgressIndicator(
            value: session.completed / session.rounds,
            minHeight: 6,
            semanticsLabel: '本组计算进度',
          ),
          const SizedBox(height: 8),
          Text(
            '$status · ${session.completed}/${session.rounds} 轮',
            style: style.bodyMedium?.copyWith(
              color: session.status == TrialStatus.failed
                  ? scheme.error
                  : scheme.onSurface,
            ),
          ),
          if (session.running && !session.busy) const Text('准备开始独立 Isolate'),
          if (active) const LinearProgressIndicator(semanticsLabel: '观察动画是否流畅'),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => setState(() => taps++),
                icon: const Icon(Icons.touch_app_outlined),
                label: const Text('点击测试响应'),
              ),
              Text('计数: $taps'),
            ],
          ),
          const Divider(height: 24),
          _Comparison(session: session, only: only),
          ObservationReview(port: session),
          if (only == null) ...[
            const Divider(),
            _Recipe(session: session),
            Wrap(
              spacing: 10,
              children: [
                TextButton(
                  onPressed: active ? null : () => _open(ComputeMode.main),
                  child: const Text('不使用 Isolate (卡顿示例)'),
                ),
                TextButton(
                  onPressed: active ? null : () => _open(ComputeMode.worker),
                  child: const Text('使用 Isolate (流畅示例)'),
                ),
              ],
            ),
          ],
        ],
      );
    },
  );

  Widget _options(
    String label,
    List<int> choices,
    int selected,
    ValueChanged<int> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(label),
        for (final n in choices)
          ChoiceChip(
            label: Text(n >= 10000 ? '${n ~/ 10000} 万' : '$n 轮'),
            selected: n == selected,
            onSelected: session.active
                ? null
                : (yes) {
                    if (yes) change(n);
                  },
          ),
      ],
    ),
  );
}

class _Comparison extends StatelessWidget {
  const _Comparison({required this.session, required this.only});
  final PrimeSession session;
  final ComputeMode? only;
  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    final lane = only;
    final lanes = lane == null ? ComputeMode.values : [lane];
    final a = session.lastSuccess(ComputeMode.main);
    final b = session.lastSuccess(ComputeMode.worker);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('当前参数下最近成功的结果', style: style.titleMedium),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) {
            final split = box.maxWidth >= 540 && lanes.length == 2;
            return Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                for (final lane in lanes)
                  SizedBox(
                    width: split ? (box.maxWidth - 12) / 2 : box.maxWidth,
                    child: _Measurement(
                      lane: lane,
                      sample: session.lastSuccess(lane),
                    ),
                  ),
              ],
            );
          },
        ),
        if (a != null &&
            b != null &&
            !session.active &&
            !session.interrupted &&
            session.status == TrialStatus.complete &&
            (a.target.revision - b.target.revision).abs() == 1 &&
            (a.target == session.target || b.target == session.target)) ...[
          const SizedBox(height: 10),
          Text(_verdict(a, b), style: style.titleSmall),
        ],
        const SizedBox(height: 6),
        Text(
          '总耗时包含调度、启动和消息传递；计算耗时仅累计各轮算法用时。不同设备与构建模式的结果可能不同。',
          style: style.bodySmall,
        ),
      ],
    );
  }

  String _verdict(ExperimentSnapshot a, ExperimentSnapshot b) {
    final first = a.observation!.values;
    final second = b.observation!.values;
    if (first['primes'] != second['primes']) return '两组素数数量不同，请检查算法。';
    final delta = (second['elapsedUs'] as int) - (first['elapsedUs'] as int);
    if (delta.abs() < 100) return '两组结果一致，总耗时相差不足 0.1 ms。';
    return '两组结果一致。独立 Isolate 总耗时比主 Isolate ${delta > 0 ? '多' : '少'} ${PrimeSession.ms(delta.abs())} ms。';
  }
}

class _Measurement extends StatelessWidget {
  const _Measurement({required this.lane, required this.sample});
  final ComputeMode lane;
  final ExperimentSnapshot? sample;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final values = sample?.observation?.values;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: lane == ComputeMode.main
            ? theme.colorScheme.surfaceContainerHigh
            : theme.colorScheme.secondaryContainer,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${lane.label}${sample == null ? '' : ' · v${sample!.target.revision}'}',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Text(
            values == null
                ? '尚无记录'
                : '${PrimeSession.ms(values['elapsedUs'])} ms',
            style: theme.textTheme.headlineSmall,
          ),
          Text(
            values == null
                ? '完成后显示总耗时'
                : '计算 ${PrimeSession.ms(values['computeUs'])} ms',
          ),
          Text(values == null ? '每轮素数 —' : '每轮素数 ${values['primes']}'),
        ],
      ),
    );
  }
}

/// Export only the bounded workload. Restoring parameters never starts work.
class _Recipe extends StatefulWidget {
  const _Recipe({required this.session});
  final PrimeSession session;
  @override
  State<_Recipe> createState() => _RecipeState();
}

class _RecipeState extends State<_Recipe> {
  final _text = TextEditingController();
  String? _message;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('导入与导出实验参数'),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('复制下方参数码即可分享。导入只设置上限和轮数，不会运行任务或导入测量结果。'),
        SelectableText(session.recipe),
        TextField(
          controller: _text,
          enabled: !session.active,
          maxLength: 32,
          decoration: const InputDecoration(labelText: '粘贴参数码'),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: session.active
                  ? null
                  : () {
                      final ok = session.restore(_text.text);
                      setState(
                        () => _message = ok
                            ? '已应用参数，请手动运行。'
                            : '无效参数码，请检查版本、上限和轮数。',
                      );
                    },
              child: const Text('应用参数'),
            ),
            if (_message != null) Text(_message!),
          ],
        ),
      ],
    );
  }
}
