import 'package:flutter_forge_app/module_registry/app_platform_scope.dart';
import 'package:flutter_forge_app/module_registry/app_platform_snapshot.dart';
import 'package:flutter_forge_app/module_registry/module_platform_policies.dart';
import 'package:forge_scene_viewer/forge_scene_viewer.dart';
import 'package:material_ui/material_ui.dart';

import 'gcode_parser_page.dart';
import 'gcode_topic_page.dart';

class GcodeHostPage extends StatefulWidget {
  const GcodeHostPage({
    super.key,
    this.probe = AndroidGpuHost.queryCapabilities,
  });
  final Future<AndroidGpuHost> Function() probe;
  @override
  State<GcodeHostPage> createState() => _GcodeHostPageState();
}

class _GcodeHostPageState extends State<GcodeHostPage> {
  late final _android = Future<AndroidGpuHost>.sync(widget.probe);

  @override
  Widget build(BuildContext context) {
    final host =
        context
            .dependOnInheritedWidgetOfExactType<AppPlatformScope>()
            ?.platform ??
        AppPlatformSnapshot.detect();
    final policy = modulePlatformPolicies['gcode_visualizer']!;
    if (!policy.supportsFeature('gcode_render', host)) {
      return const GcodeParserPage();
    }
    if (host.platform != AppTargetPlatform.android) {
      return GcodeTopicPage(
        advanced: policy.supportsFeature('gcode_raster_compare', host),
      );
    }
    return FutureBuilder<AndroidGpuHost>(
      future: _android,
      builder: (_, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data == AndroidGpuHost.eligible) {
          return const GcodeTopicPage(advanced: false);
        }
        return GcodeParserPage(
          notice: snapshot.data == AndroidGpuHost.unsupported
              ? '系统版本或架构不符合绘制要求，仍可解析。绘制需要 Android 10+、ARM64 和 Flutter GPU。'
              : '未确认绘制条件，已启用解析。绘制需要 Android 10+、ARM64 和 Flutter GPU。',
        );
      },
    );
  }
}
