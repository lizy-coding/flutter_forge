import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../shared/learning/learning_scaffold.dart';
import 'replay_scenario.dart';

class StreamEventReplayEntry extends StatefulWidget {
  const StreamEventReplayEntry({super.key});

  @override
  State<StreamEventReplayEntry> createState() => _StreamEventReplayEntryState();
}

class _StreamEventReplayEntryState extends State<StreamEventReplayEntry> {
  // Deliver each fixture event within its button press so replay needs no clock.
  final _events = StreamController<ReplayEvent>(sync: true);
  final _timeline = <({ReplayEvent event, String decision})>[];
  late final StreamSubscription<ReplayEvent> _subscription;
  var _scenario = ReplayScenario.search;
  int? _currentGeneration;
  String? _latestArrival;
  String? _currentResult;

  @override
  void initState() {
    super.initState();
    _subscription = _events.stream.listen((event) {
      setState(() {
        final String decision;
        if (event.result == null) {
          _currentGeneration = event.generation;
          _latestArrival = null;
          _currentResult = null;
          decision = '更新当前${_scenario.generationLabel}';
        } else {
          _latestArrival = event.result;
          if (event.generation == _currentGeneration) {
            _currentResult = event.result;
            decision = '接收，${_scenario.generationLabel}匹配';
          } else {
            decision = '丢弃，属于旧${_scenario.generationLabel}';
          }
        }
        _timeline.add((event: event, decision: decision));
      });
    });
  }

  void _step() {
    final index = _timeline.length;
    if (index < _scenario.events.length) _events.add(_scenario.events[index]);
  }

  void _reset(ReplayScenario scenario) {
    setState(() {
      _scenario = scenario;
      _currentGeneration = null;
      _latestArrival = null;
      _currentResult = null;
      _timeline.clear();
    });
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    unawaited(_events.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    final step = _timeline.length;
    final finished = step == _scenario.events.length;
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
                  selected: scenario == _scenario,
                  onSelected: (selected) {
                    if (selected) _reset(scenario);
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(_scenario.description),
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
                onPressed: step == 0 ? null : () => _reset(_scenario),
                child: const Text('从头回放'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('当前状态', style: style.titleMedium),
          Text('当前${_scenario.generationLabel}：${_currentGeneration ?? '未建立'}'),
          Text('按到达顺序更新：${_latestArrival ?? '等待结果'}'),
          Text('校验归属后更新：${_currentResult ?? '等待结果'}'),
          const Divider(height: 24),
          Text(
            '事件时间线 $step/${_scenario.events.length}',
            style: style.titleMedium,
          ),
          for (final (index, row) in _timeline.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${index + 1}. ${row.event.source} · ${_scenario.generationLabel} '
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
