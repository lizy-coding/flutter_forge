import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';
import 'package:material_ui/material_ui.dart';

import 'prime_job.dart';
import 'prime_workbench.dart';

class WithoutIsolatePage extends StatelessWidget {
  const WithoutIsolatePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const LearningScaffold(
      title: '不使用 Isolate',
      interactiveDemo: PrimeWorkbench(only: ComputeMode.main),
      sections: [
        LearningObjectives(
          objectives: [
            '理解主 Isolate 被阻塞时界面卡顿的原理',
            '对比使用和不使用 Isolate 时的界面响应差异',
            '掌握计算密集型任务对 UI 性能的影响',
          ],
        ),
        ConceptChips(concepts: ['Isolate', '主线程', 'UI 卡顿', '计算密集型', '事件循环']),
        CodeSnippetCard(
          title: '主线程计算的问题',
          code:
              '// 主线程执行大量计算\n'
              'Future<void> _findPrimes() async {\n'
              '  for (int i = 0; i < 12; i++) {\n'
              '    countPrimes(300000); // 阻塞 UI\n'
              '    await Future.delayed(Duration.zero);\n'
              '  }\n'
              '}',
          explanation: '计算在事件循环中执行，阻塞了 UI 渲染和手势处理。',
        ),
        ExerciseCard(
          task: '点击"开始计算"后尝试点击测试按钮和观察动画，感受界面卡顿程度。',
          hint: '对比"使用 Isolate"页面，体验两种方式的响应差异。',
        ),
      ],
    );
  }
}
