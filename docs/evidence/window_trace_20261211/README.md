# Forge × Trace Diagnose：窗口联动探索（2026-12-11）

本轮围绕 ADR 0023 的模块专注窗口，先补齐打开尝试的可关联证据，再据真实日志修复问题。Forge 与 Trace Diagnose 都是当前本地工作树，未提交、未推送；不是发布验收。Trace Diagnose 独立运行，没有成为 Forge 的依赖或强制门禁。

## 真实宿主发现与修复

macOS Debug / Flutter 3.50.0 / Impeller MetalSDF。通过 CUA 的辅助功能操作与截图执行：基础机制 → 三棵树模块 → 创建专注窗口 → 切回主窗口 → 重复打开 → 主窗口管理面板关闭 → 重开。两轮都看到新建与重开后的模块根，主窗口保持模块内容；复用的控制器 ID 相同，管理列表只有一条模块记录。未做原生窗口总数测量，未跑计数器状态流程，不能覆盖 Windows 的物理输入、焦点和 HWND 验收。

| 完整原始日志分析 | 修复前 | 修复后 |
| --- | --- | --- |
| 打开尝试成功 / 配对 | 3 / 3 | 3 / 3 |
| 新建 / 复用观察 | 2 / 1 | 2 / 1 |
| `runtime_exception` | 2 | 0 |
| 扫描完整、无丢弃 | 是 | 是 |

两次新建窗口虽已显示，仍各有一次 `setState() or markNeedsBuild() called during build`。堆栈指向 `chinese_experiment.dart` 的 `_routeChanged`：scheduler 为 idle 并不保证没有组件构建。修复为统一合并至 post-frame 更新，不改语言规则与窗口路由。新增回归在修复前确实复现原断言，修复后通过。修复后重新构建并冷启动，而非只验证主窗口热重载。

这是异常修复和诊断能力改进，不是性能提升结论。Debug 的管理器耗时包含不同启动与等待条件，不是首帧、GPU 或自然焦点耗时，未做性能基准对照。另观察到子窗口 AX 只暴露应用壳，教学内容以截图检查；核心分析识别到了异常但 `frames` 为空，后续可针对堆栈提取做定向优化。

## 诊断链改进

- Forge 为每次实际打开尝试输出 `window_open` 的开始与唯一终态，以及 session / operation ID。控制器分配之前失败也能记录，复用显示失败但重建成功时整次尝试仍是成功。相同模块并发调用共享尝试，不把一次操作数成多次。超时依据异常类型，日志消费者异常不改变窗口结果。
- Trace 分析包 0.2.0 保留模块、耗时和错误类型等可选标量，关联规则不变。旧记录仍只作单点观察。
- `tool/prepare_window_trace.py` 保留事件前缀和匿名关联 ID，移除自由文本错误、堆栈与原始身份。旧 PowerShell 导出丢失前缀和关联字段的问题已修正。已登记独立的 `window-trace-tools-tests`，没有修改 CI 或质量门禁语义。

## 材料与证据范围

- `macos-before.log` / `macos-after.log`：各 9 条真实宿主窗口事件，`synthetic=false`。它们只保留结构化窗口事件，不能用其异常为零来推断完整原始日志无异常。
- `macos-before.exceptions.log`：完整原日志中两条实际异常的短摘录，注释给出原行号；不是注入异常。对应 `.report.json` 可独立复放。
- `manager.synthetic.log`：33 项管理器定向测试输出的脱敏记录，所有事件标为 `synthetic=true`。38 次尝试中 27 成功、7 失败、4 超时，全部配对；失败来自 Fake 平台/故障注入，不是实机故障率。
- `*.report.json`：Trace Diagnose 输出，来源位置指向上述脱敏文件。完整原始日志分析统计与哈希在 `provenance.json`，原始日志仅留本地临时目录。匿名 ID 在每个导出文件内稳定，不能跨文件关联。
- `forge.analysis.json`：来自 Trace Diagnose `fixtures/analysis-pack/forge-window/forge.json` 的 0.2.0 冻结副本，仅作为本次复放材料。

## 执行与复放

从 Forge 根目录执行，Trace CLI 路径按实际安装位置替换：

```bash
# 单元与 Widget 回归
(cd apps/flutter_forge && flutter test --no-pub test/shared/multi_window_manager_test.dart test/shared/experiment_navigator_locale_test.dart test/shared/localization_test.dart test/shared/category_window_lifecycle_test.dart)
PYTHONDONTWRITEBYTECODE=1 python3 tool/prepare_window_trace_test.py
PYTHONDONTWRITEBYTECODE=1 python3 tool/windows_ui_acceptance_test.py
PYTHONDONTWRITEBYTECODE=1 python3 tool/automation_test.py
bash tool/quality_gate.sh

# 实际采集：每轮保存到新文件，手工执行上面的窗口流程，结束后再分析
(cd apps/flutter_forge && flutter run --no-pub -d macos) > /tmp/forge-window-new.log 2>&1
python3 tool/prepare_window_trace.py --input /tmp/forge-window-new.log --output /tmp/forge-window-new.redacted.log --platform macos --capture flutter-run-debug-stdout

# 直接回放已脱敏事件；完整原日志也应单独分析
/path/to/trace-diagnose analyze --format json --analysis-pack docs/evidence/window_trace_20261211/forge.analysis.json docs/evidence/window_trace_20261211/macos-after.log
/path/to/trace-diagnose analyze --format json docs/evidence/window_trace_20261211/macos-before.exceptions.log
```

Trace 仓库执行 `cargo test --locked`，覆盖 19 项分析/CLI 集成测试，含新增可选属性与早期日志兼容测试。Forge 管理器 33 项通过，语言与窗口相关 Widget 10 项通过，脱敏脚本 9 项通过，Windows 驱动脚本 33 项通过，automation 自测 18 项通过、1 项跳过。最终 `bash tool/quality_gate.sh` 五阶段全部通过（生成物、格式、bare analyze、workspace 与工具测试、模块测试存在性）；没有把任何模拟结果记作 Windows 真机通过。

Windows 真机未验，剩余步骤见 `docs/TESTING.md` 的 Windows 专项。精确主路由 URI、原生窗口数、首帧时序、自然焦点、真实实验状态保留等仍按宿主分别验收。本轮没有修改 G-code 或发布流程。

## 本轮改动文件

Forge 的产品代码仅改 `apps/flutter_forge/lib/shared/multi_window/multi_window_manager.dart` 与 `apps/flutter_forge/lib/module_registry/chinese_experiment.dart`；测试为 `test/shared/multi_window_manager_test.dart` 与新增 `test/shared/experiment_navigator_locale_test.dart`（相对 App）。辅助代码为 `tool/prepare_window_trace.py`、对应 `_test.py`、catalog 登记和 `docs/TESTING.md`。本目录保存脱敏复放证据。

Trace Diagnose 仅更新 `fixtures/analysis-pack/forge-window/forge.json`、`tests/forge_window_pack.rs`、`docs/forge-window-replay.md`，未修改 Rust 分析核心或公共报告 schema。两仓库原有未提交内容均保留。
