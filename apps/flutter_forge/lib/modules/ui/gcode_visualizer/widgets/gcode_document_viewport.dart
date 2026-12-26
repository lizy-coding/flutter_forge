import 'dart:async';
import 'package:material_ui/material_ui.dart';

/// Keep one-finger page scrolling available until the learner opts into
/// manipulating the preview. Changing the program resets the camera.
class GcodeDocumentViewport extends StatefulWidget {
  const GcodeDocumentViewport({super.key, required this.buildCanvas});
  final Widget Function(ValueChanged<Object>) buildCanvas;

  @override
  State<GcodeDocumentViewport> createState() => _GcodeDocumentViewportState();
}

class _GcodeDocumentViewportState extends State<GcodeDocumentViewport> {
  bool _failed = false;
  bool _inspect = false;
  final _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _reset() {
    _transform.value = Matrix4.identity();
    setState(() {
      _inspect = false;
      _failed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('二维 GPU 绘制不可用。可继续查看源码、指令和进度，或返回解析页。'),
            OutlinedButton(onPressed: _reset, child: const Text('重试绘制')),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: IgnorePointer(
            ignoring: !_inspect,
            child: InteractiveViewer(
              transformationController: _transform,
              child: widget.buildCanvas(
                (_) => scheduleMicrotask(() {
                  if (mounted) setState(() => _failed = true);
                }),
              ),
            ),
          ),
        ),
        TextButton.icon(
          onPressed: _inspect ? _reset : () => setState(() => _inspect = true),
          icon: Icon(_inspect ? Icons.fit_screen : Icons.pinch),
          label: Text(_inspect ? '复位并恢复滚动' : '双指缩放与平移'),
        ),
      ],
    );
  }
}
