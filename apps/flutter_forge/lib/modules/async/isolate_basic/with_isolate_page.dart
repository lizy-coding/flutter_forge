import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import 'package:material_ui/material_ui.dart';

import 'prime_job.dart';
import 'prime_workbench.dart';

class WithIsolatePage extends StatelessWidget {
  const WithIsolatePage({super.key, this.spawn});
  final WorkerSpawn? spawn;

  @override
  Widget build(BuildContext context) {
    return LearningScaffold(
      title: '使用 Isolate',
      interactiveDemo: PrimeWorkbench(only: ComputeMode.worker, spawn: spawn),
      sections: const [
        LearningObjectives(
          objectives: [
            '理解 Isolate 在 Flutter 中的工作原理',
            '掌握 Isolate.spawn 创建独立 Isolate 的方法',
            '学会使用 SendPort/ReceivePort 进行 Isolate 通信',
          ],
        ),
        ConceptChips(
          concepts: [
            'Isolate',
            '多线程',
            'SendPort',
            'ReceivePort',
            '并发计算',
            'UI 流畅度',
          ],
        ),
        CodeSnippetCard(
          title: 'Isolate 基本使用',
          code:
              'final receivePort = ReceivePort();\n'
              'await Isolate.spawn(entryPoint, message,\n'
              '  onError: errorPort.sendPort);\n'
              'await for (final msg in receivePort) {\n'
              '  // 处理计算结果\n'
              '}',
          explanation: 'Isolate.spawn 创建独立内存的 Isolate，通过 Port 进行消息通信。',
        ),
        ExerciseCard(
          task: '点击"开始计算"后尝试点击测试按钮和观察动画，与"不使用 Isolate"页面对比。',
          hint: '计算在后台 Isolate 中执行，主 Isolate 保持 UI 响应的区别非常明显。',
        ),
      ],
    );
  }
}
