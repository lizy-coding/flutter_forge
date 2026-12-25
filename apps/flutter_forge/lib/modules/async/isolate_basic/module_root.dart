import 'package:material_ui/material_ui.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';

import 'prime_workbench.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const LearningScaffold(
      title: 'Isolate 并发对比',
      interactiveDemo: PrimeWorkbench(),
      sections: [
        LearningObjectives(
          objectives: [
            '理解 Isolate 与主线程的内存隔离机制',
            '掌握 Isolate.spawn + SendPort/ReceivePort 通信模式',
            '对比有/无 Isolate 时 UI 流畅度差异',
          ],
        ),
        ConceptChips(
          concepts: [
            'Isolate',
            'SendPort',
            'ReceivePort',
            '并发',
            'UI 流畅度',
            '耗时计算',
          ],
        ),
        CodeSnippetCard(
          title: 'Isolate 基础用法',
          code:
              'final receivePort = ReceivePort();\n'
              'await Isolate.spawn(\n'
              '  computeTask,\n'
              '  receivePort.sendPort,\n'
              ');\n'
              'receivePort.listen((result) {\n'
              '  // 接收计算结果\n'
              '});',
          explanation: 'Isolate.spawn 在新 Isolate 中执行函数，通过 Port 通信。',
        ),
        CommonPitfalls(
          pitfalls: [
            'Isolate 间不能共享变量 — 必须通过消息传递，无法直接访问主线程数据',
            'ReceivePort 需要及时关闭 — 不关闭会导致内存泄漏',
            '大量小消息的性能开销 — 频繁跨 Isolate 通信可能得不偿失',
          ],
        ),
        ExerciseCard(
          task: '保持上限不变，分别运行 1 轮和 12 轮。观察启动成本、总耗时和按钮响应的变化。',
          hint: '先在观测回看中固定一条参照，再调整工作量。保持界面流畅和缩短总耗时是两个不同的目标。',
        ),
      ],
    );
  }
}
