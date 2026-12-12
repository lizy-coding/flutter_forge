import 'package:material_ui/material_ui.dart';
import 'package:flutter_forge_app/shared/learning/learning_scaffold.dart';

class GcodeVisualizerPage extends StatelessWidget {
  const GcodeVisualizerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const LearningScaffold(
      title: 'G-code 轨迹实验专题',
      interactiveDemo: _UnavailableDemo(),
      sections: [
        LearningObjectives(
          objectives: ['了解 G-code 轨迹视觉化', '识别 Web 与原生 GPU 能力边界'],
        ),
        CommonPitfalls(
          pitfalls: ['本专题入口目前仅开放 macOS，其他平台需独立验证', '不能仅根据 Web 构建成功开放该模块'],
        ),
      ],
    );
  }
}

class _UnavailableDemo extends StatelessWidget {
  const _UnavailableDemo();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'G-code 轨迹实验专题当前未开放 Web 预览。',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }
}

class GcodeTopicPage extends GcodeVisualizerPage {
  const GcodeTopicPage({super.key});
}
