# 测试指南

Windows MSIX 的下载、哈希/证书核对、开始菜单激活、核心交互、真机扩展与卸载清理见
[跨设备测试清单](../apps/flutter_forge/windows/store/TEST_CHECKLIST.md)。清单随 Actions artifact 一起提供；安装包验收与源码宿主集成分别记录。

## 统一入口

自动化执行单元统一登记在 `tool/automation_catalog.json`。每条记录只保存 ID、入口、执行 adapter、适用宿主、显式前置条件和超时，不逐条登记数百个单元断言，也不复制模块支持白名单。

```bash
# 仓库根目录；只列出用例，不执行
python3 tool/automation.py list
# 默认只运行 smoke，一次 Flutter 调用；报告目录必须是新目录
python3 tool/automation.py run --platform local --output /tmp/forge-smoke-local
python3 tool/automation.py run --platform web --output /tmp/forge-smoke-chrome
python3 tool/automation.py run --platform macos --output /tmp/forge-smoke-macos
python3 tool/automation.py run --platform windows --output C:/temp/forge-smoke-windows
python3 tool/automation.py run --platform android --device <android-id> --output /tmp/forge-smoke-android
```

`local` 是当前主机 Flutter tester 的平台分支模拟；`web` 是 Chrome 中的 Widget 测试；macOS/Windows/Android 是实际宿主集成。报告的 `evidence` 区分这三种范围。Android 设备 ID 还会核对 `flutter devices --machine`；不能将 macOS 设备或主题平台覆盖当成 Android 主机结果。iOS 尚无宿主，保留平台模型/Widget 测试，不注册虚假原生执行项。

默认 smoke 只执行一次共用流程：启动首页 → 分类 → 三棵树模块 → 返回 → 搜索/恢复 → 弹窗与列表子路由。两种确定性模块共用一次 App 挂载，不访问真实模型、外设、媒体或 GPU，不遍历全部模块。扩展目录回归保留为单独的 `catalog` 执行项。

## macOS 实验交互专项

在仓库根目录使用新的输出目录，保持测试窗口可见。两项均使用 macOS Flutter 宿主和测试器手势，无需网络模型或设备。

```bash
python3 tool/automation.py run --platform macos --case agent-lab-host --case genui-soak --output /tmp/forge-labs-01
```

- `agent-lab-host` 从应用路由进入配送实验，执行三路对照、手动接管、运行中退出及重新进入。自动评测逐一执行六个场景与三条路径。全部符合预期时，11 项完成交付，7 项按预期受阻、不可达或在核对结果时停止。语义路径使用挂载控件的回调。缺失语义控件、超时、中断或重复样本不能判为整批通过。
- `genui-soak` 在开启语义的宿主上做 24 轮固定协议回放，核对布局观测，并在演示中拖动滑块接管。在线生成、系统级辅助功能操作和真实硬件另行验收。

人工复核时，在「Agent 决策实验室」选择「回执丢失」，核对 A2 到 B2 仅移动一次。选择「状态过期」，应看到旧计划被拒绝，重新观察后才有下一次调用。选择「结果不符」，应在 A2 停止，预期位置为 B2。展开「执行轨迹与状态差异」，定位异常并固定一步，前后翻阅时地图和调用数不变。复制轨迹 JSON 后检查步骤、输入输出和回执。仅「按此配置重新运行」会从起点重做该轮。历史记录只在当前页面会话内保留。

## 核心交互与 adapter

Windows 真机报告中的开始菜单重启与原生标题栏复核使用以下显式专项，不进入默认 smoke。
Windows 稳定单窗版本仅使用下列单窗用例。MSIX 先用 `Get-AppxPackage -Name Forest.FlutterForge.LocalTest` 取得安装目录，在解锁的交互桌面执行：

```powershell
# WIN-01：每轮由测试者仅从开始菜单启动；脚本不通过 AppsFolder 或直接执行 EXE 兜底
python tool/windows_ui_acceptance.py --exe '<InstallLocation>/flutter_forge.exe' --output C:/temp/forge-start-menu-01 --launch-mode manual-start-menu --cases single_window --iterations 10
# WIN-02：验收主窗口内导航、入口关闭、计数保持、最大化/还原和 Alt+F4
python tool/automation.py run --platform windows --case windows-single-ui --exe '<InstallLocation>/flutter_forge.exe' --output C:/temp/forge-caption-01
```

第一条必须直接从可交互终端执行，按每轮提示操作；没有终端、已存在同路径进程或无法唯一识别新 PID 时为 BLOCKED。
每次手工开始菜单确认最多等待 180 秒，超时为 BLOCKED。该手工入口直接执行，不受统一 runner 的进程级总时限保护；catalog 中的预算不能当成它已具备总进程超时。
它记录测试者确认的开始菜单来源、PID、每轮时间与退出结果；不是机器自动证明开始菜单点击，也不替代 AppModel 原始激活事件。
结束时（包括失败路径）只读采集该时间段中匹配应用路径/包身份的 AppModel/TWinUI XML，保存在 `activationEvents`；禁用、无法访问或可能截断分别标记，不开启系统日志，不把“无事件”当成成功或产品失败。
失败后不会终止测试者启动的进程，便于继续观察。应用标准输出无法附加时 `applicationLogCaptured=false`，不能据此断言应用没有日志错误。
第二条每次原生点击重新读取 DWM 按钮边界，并用实际最大化状态确认响应；主窗口保存调整前/最大化/还原截图，图标可辨性继续标为 `PENDING`，必须人工核对。
Snap、最小化、F11、跨 DPI、主题和读屏继续按测试清单各自复核，不能由该最大化/还原专项自动判为通过。

### Windows 单窗口原生拦截和资源采样

在 Flutter 3.50.0 Windows 开发主机执行 `python tool/automation.py run --platform windows --case windows-single-native --output C:/temp/forge-native-01`。该用例验证直接调用插件被拒绝、原生清单仍只有主窗口、模块导航正常。须重新构建原生程序，热重载不能改变 CMake 定义。使用已安装 EXE 的 UIA 复验须另行运行。记录真实构件 SHA、工作区补丁哈希、EXE 哈希、系统、驱动、缩放和构建模式。

独立资源采样不启动或关闭程序。安装 `python -m pip install psutil`，在目标进程稳定后执行以下命令，替换真实 PID 与路径。采集时保持该进程存活，结束后再人工退出并核对 WER。

```powershell
python tool/windows_resource_probe.py --pid 1234 --exe "C:/path/flutter_forge.exe" --seconds 1800 --output C:/temp/forge-resources-01
```

每秒记录存活进程树，按 PID、创建时间区分实例，保留每进程工作集、累计 CPU 秒、私有内存、线程、句柄和 GDI/USER。预热 3 轮，首页静置 60 秒，30 轮进入模块、操作、返回，最后同页静置至少 60 秒，记录动作时间。summary.json 的首末各 10 个采样点中位数差只用于同状态趋势观察。缺失、不完整或进程提前退出不得判通过；CAPTURED 仅表示采样完成。GPU 显存、退出后残留和崩溃事件另查。对照同机同负载，记录完整曲线，不按单次工作集增量判泄漏。

### Windows 模块专注窗口专项（ADR 0023）

以下仅针对显式支持多窗口的历史构件或后续实验构件，当前单窗口包不适用。

前置条件：中文界面、解锁的 Windows 交互桌面、主窗口宽度至少 600dp、多窗口能力可用；关闭同构件的其他进程。安装 `python -m pip install -r tool/windows_acceptance_requirements.txt`。源码构建与安装包结果分别记录，不能混用版本。以下命令在仓库根目录运行，输出目录必须不存在：

```powershell
# provenance.json 填写实际构件的 sourceSha、dirtyPaths、version、buildMode、
# flutterVersion、engineRevision、构建来源；不能用本机 SDK 版本冒充候选包版本。
python tool/windows_ui_acceptance.py --exe 'C:/path/flutter_forge.exe' --output C:/temp/forge-module-focus-01 --build-info C:/temp/provenance.json --cases main_with_child reuse distinct_modules reopen alt_f4_child --iterations 1
```

- `main_with_child`：主窗口从「基础机制」进入「三棵树与生命周期」，再点击模块页工具栏「在专注窗口打开」。子窗口标题为模块名、内容为模块根、本地返回禁用；主窗口仍显示原模块根。普通分类点击不创建窗口。
- `reuse`：在子窗口进入「State 生命周期」，确认 `Counter: 0`，点击 `setState +1` 到 1；从主窗口重复打开，必须同 HWND、总窗口数为 2，且仍显示 `Counter: 1`。
- `distinct_modules`（替代旧 `rapid_categories`）：打开同属「基础机制」的「三棵树与生命周期」和「事件循环与微任务」，要求不同 HWND、总窗口数为 3、各自内容正确。该场景是确定性的顺序打开，不宣称并发创建/压力覆盖。
- `reopen` / `alt_f4_child`：先修改子窗口状态，再用原生关闭按钮/Alt+F4 关闭，观察焦点自然回主窗口且只剩主窗口。`reopen` 再打开后必须回模块根，进入实验时从 0 开始。Windows 可回收 HWND，因此重开不要求句柄数值一定不同。

每轮 `window-observations.jsonl` 分开保存打开请求、原生窗口创建或找到（允许隐藏窗口）、焦点、内容可见及非空白截图、实际窗口数、主窗口打开前后的内容。打开时的截图不主动激活窗口，关闭后先观察焦点再进行后续点击；焦点观察本身不调用激活；失败前已写出的阶段仍保留。没有后续阶段记录表示未完成，不能由窗口创建推断首帧成功。`first-frame-visible` 是 UIA 内容与截图的首次可见观察，**不是引擎首帧时间或 GPU 测量**；复用时是既有页面可见观察。

`result.json` 记录 Windows 系统版本、实际 EXE SHA256、PE 文件版本数值、可选构件来源、PID/HWND 和截图待复核状态。缺少 `--build-info` 时来源为 `NOT_CAPTURED`；必须补齐构件版本与引擎来源后才能形成完整验收记录。`window-count` 统计该 PID 的全部顶层窗口（含隐藏窗口），不只统计标题匹配者。主窗口路由保持目前由模块内容前后相同作 UI 证据，未读取 Router URI；精确 URI 与模块入口卡片的直接打开路径需另行验收。子页打开、跨模块主窗口跳转和管理窗口面板也不由本专项自动覆盖。

### Trace Diagnose 日志采集

平台：**Windows 实际宿主**。优先从上述 direct 模式每轮的 `application.log` 提取 `[multi-window]`；若为空，标记未采集，不解释为无错误。可使用以下源码 Debug 采集路径，再手工执行上面的打开、复用、关闭与重开步骤；这是另一构件/采集方式，单独记录，不能拼成候选包自动验收结果：

```powershell
# 窗口一：记录本次源码 SHA、脏树和 SDK/engine；运行后手工操作，不注入失败
New-Item -ItemType Directory C:/temp/forge-focus-trace-01
git rev-parse HEAD | Out-File C:/temp/forge-focus-trace-01/source.txt
git status --short | Out-File C:/temp/forge-focus-trace-01/dirty.txt
flutter --version --machine | Out-File -Encoding utf8 C:/temp/forge-focus-trace-01/flutter.json
Push-Location apps/flutter_forge
flutter run -d windows --debug 2>&1 | Tee-Object -FilePath C:/temp/forge-focus-trace-01/raw.log
Pop-Location
# 退出后从仓库根目录导出；保留 [multi-window] 前缀和匿名关联 ID
python tool/prepare_window_trace.py --input C:/temp/forge-focus-trace-01/raw.log --output C:/temp/forge-focus-trace-01/multi-window-redacted.log --platform windows --capture flutter-run-debug-stdout
# 独立安装的 Trace Diagnose CLI 与 Forge 分开管理，不是 App 或门禁依赖
C:/tools/trace-diagnose.exe analyze --format json --analysis-pack C:/tools/trace-diagnose/fixtures/analysis-pack/forge-window/forge.json C:/temp/forge-focus-trace-01/multi-window-redacted.log

```

提交给 Trace Diagnose 前人工复核脱敏文件，仅附构件元数据及相关阶段的 HWND 匿名映射；原始日志留本地。非 JSON 的同步警告未包含在白名单导出中，如需诊断，先人工脱敏再附。`create_window` 是管理器创建/就绪链完成的日志，不能单独证明原生首帧或焦点。任何 mock、注入超时、合成失败样本都必须另标 `synthetic=true` 与注入方式，不能称为 Windows 真机故障。

联动诊断（2026-12-11）：`window_open` 在可能失败的前置工作前输出 `started`，并以同一 `sessionId` / `operationId` 输出一次 `succeeded`、`failed` 或 `timed_out`。同模块并发调用共享一次尝试；每个后续打开有新操作 ID。管理器实例作为 session 作用域，控制器分配前已可关联；不以控制器 ID 配对打开尝试。超时仅按 `TimeoutException` 类型分类，错误文字不触发超时结论。旧 `create_window` / `reuse_window` / 失败观察继续保留，中途显示失败后恢复成功不会将整次尝试判成失败。

`prepare_window_trace.py` 是标准库脱敏辅助脚本，输出必须是新文件。它保留阶段、耗时、匿名 ID，以及本专项两条模块路径 `/tree-state`、`/microtask`；其他模块路径和自由文本不导出。它不会补造缺失 ID 或结束事件。`text_warnings` 表示省略的旧文本警告，需在本地原始日志中排查；`malformed`、`oversized` 或零导出会退出 2，不能声称完整取证。测试平台采集必须加 `--capture flutter-test-fake-platform --synthetic`。导出文件只包含窗口事件，不能替代对完整原始日志的异常分析。脚本测试已登记为 `window-trace-tools-tests`，可运行 `python3 tool/automation.py run --platform local --case window-trace-tools-tests --output <new-dir>`。

本次迁移验证（2026-12-10）：执行主机为 macOS，仅跨主机脚本测试；**Windows 真机未验**，无实际 Windows 窗口数、焦点、首帧或构件版本结果。上述为可执行采集步骤，尚无新采集的 Windows 日志样本。 本地执行结果：`PYTHONDONTWRITEBYTECODE=1 python3 tool/windows_ui_acceptance_test.py` 33 项通过；同环境 `tool/automation_test.py` 19 项中 18 通过、1 跳过，`tool/windows_self_test_test.py` 25 项通过。`bash tool/quality_gate.sh` 五阶段全部通过；这些均不构成 Windows 宿主验收，测试输出中的模拟 PASS/FAIL/BLOCKED 仅为 fixture 结果。

共用代码在 `apps/flutter_forge/test/support/automation/`，只属于测试层，不进入业务能力层。

| 文件 | 职责 |
| --- | --- |
| `app_fixture.dart` | 创建 App/Router/Theme/History；测试持有并在 finally 中释放，不写用户偏好 |
| `interactions.dart` | 有界等待、连续动画下的帧推进、定位唯一且可命中的真实点击、收集 Flutter 错误 |
| `platform_adapter.dart` | 桌面工作台、紧凑 Drawer、Web/移动搜索与返回的差异；模块准入从 registry 查询 |
| `smoke_scenarios.dart` | 一份核心用户流程，供模拟平台 Widget、Chrome 和原生集成复用 |

交互标准：

1. **定位**：优先已有 Key，并限定当前页面/对话框范围；多个匹配不能随意取第一个。滚动容器的 `.first` 仅用于选定页面持有的外层 Scrollable。
2. **输入**：共用点击函数确认唯一、滚动居中并等待可命中，再调用 `tester.tap`；不直接调用 onPressed 冒充用户点击，不忽略遮挡警告。
3. **等待**：以页面/状态断言为准并设置上限；需要推进动画时使用有界帧推进。GPU、视频或流式页面不能无界等待 settle。由统一 runner 执行的项还有进程级超时；手工专项的边界按其入口说明记录。
4. **断言**：同时检查路由和注册模块 Entry 挂载，不能只看到应用壳 Scaffold 就判定模块已打开。平台功能专项继续保留其业务、原生及设备断言。
5. **返回**：桌面工作台返回、移动页面返回、搜索关闭各自由 adapter 处理；嵌套子页面限定到该页面的 BackButton。Android 框架返回与 ADB 物理按键证据分开描述。
6. **释放**：通过 `withApp` 在 finally 中卸载 Widget，再释放 router/theme/history。场景内创建的硬件/网络会话仍由该场景关闭，不交给 UI fixture 偷偷管理。

`app_test.dart` 是精简后的实际宿主 smoke；`module_catalog_test.dart` 保留全模块遍历和六分类重复 Drawer 回归；Windows 文件选择、桌面材质和桌面 3D 流程复用同一 App fixture。BLE 等专项复用等待函数，独立保留设备操作和授权条件。没有为提高通过率删掉专项断言。

## 套件选择与成本

```bash
# 扩展目录；可能启动原生、网络或 GPU 模块，必须显式选择
python3 tool/automation.py run --platform macos --case catalog --output /tmp/forge-catalog
# 桌面材质专项
python3 tool/automation.py run --platform macos --case desktop-material --output /tmp/forge-material
# 仅限多窗口实验构件；每个场景仅 1 轮
python3 tool/automation.py run --platform windows --case windows-lifecycle --exe <app.exe> --output <new-dir>
# 前置条件必须由调用方确认；否则 BLOCKED，不能默默跳过
python3 tool/automation.py run --platform windows --case windows-file --ready external-file-dialog-driver --output <new-dir>
# runner/catalog 自测与 Windows 日志驱动测试不启动 App
python3 tool/automation.py run --platform local --case manager-tests --case windows-log-tests --output /tmp/forge-tool-tests
```

同一 case 重复传入会去重；只执行显式选择的项，不自动追加全量门禁、全目录、压力测试或硬件用例。多个 case 按顺序执行，不增加并发引擎和自动重试。需要压力复现时直接使用原有专项的轮数参数，结果和基础冒烟分别记录。

真实模型及 Hub 集成在目录中标为 `manual`，通过原入口及显式凭据执行；通用 runner 不收集、打印或代传 token。BLE 需要显式确认硬件与权限。不要为了让一条日常命令“全绿”而给这些用例默认填入真实服务或跳过其前置条件。

## 结果与可追溯性

每次执行写入新目录中的 `result.json` 与各项原始日志；包含源码 SHA、脏树路径、实际执行命令、证据种类、用例计数和耗时，不写入模块支持维护矩阵。Windows 原生驱动自己的报告继续持有可执行文件哈希、PID/HWND、截图及事件日志；通用报告不扩大它的证据范围。

- PASS：命令成功且 Flutter JSON reporter 确认至少一项真实用例成功，无失败事件。
- FAIL：测试失败、产品超时、报告不完整或退出非零。退出码 0 和一行“All tests passed”不能代替执行事件。
- BLOCKED：目标宿主、设备、驱动、命令或显式前置条件缺失；Flutter 全跳过也不能冒充平台通过。
- NOT_RUN：中断后未执行的后续项。失败不自动重试覆盖；Ctrl-C 只停止并清理本次创建的进程树，不按名称全局结束 App。

runner 总退出码：0=PASS、1=FAIL、2=BLOCKED、130=用户中断。不适用平台不能作为 PASS。原生 UIA、读屏器、系统文件对话框、真实 GPU 和外设验收仍使用各自实际观察，mock/主题平台注入不构成这些结果。

## 用例维护

- 新单元/Widget 测试放在 `apps/flutter_forge/test/` 或所属 package 的 `test/`，继续由原质量门禁管理，不逐项扩展 catalog。
- 新宿主集成入口登记 catalog；校验器检查 `integration_test/` 内入口完整且只登记一次，防止文件存在但没有任何执行入口。
- 可复用的只有定位、等待、Fixture 和已出现的共同流程。保留模块业务断言，不建立描述任意 UI 的 JSON DSL、插件注册框架或新的调度 DAG。
- 不复刻每个平台整份流程；优先共用函数与小型 adapter。只有宿主接口或业务语义确实不同才单独编写专项。
- 修改 catalog/runner 后执行 `PYTHONDONTWRITEBYTECODE=1 python3 tool/automation_test.py`；交互 helper 由 `test/automation/` 的定向测试覆盖。

## 原有入口与质量门禁

```bash
# 原有入口语义保留；无需同时再跑同等范围的 runner case
bash tool/quality_gate.sh
bash tool/test_all.sh
bash tool/smoke_baseline.sh
bash tool/smoke_baseline.sh --ax-soak
# 主应用定向测试从 apps/flutter_forge 执行
cd apps/flutter_forge
flutter test --no-pub test/automation
flutter test --no-pub test/shared/learning/learning_slider_test.dart
```

`quality`、`source-baseline`、`node-tools` 等 case 只是这些已有入口的显式索引，没有修改 CI 或门禁脚本语义。基线脚本保留其 GenUI、工作流和窗口回归范围，不与新的基本 UI smoke 混淆。平台专项的实施背景见 [平台自动化计划](PLATFORM_AUTOMATION_TEST_PLAN.md)。


## 无源码的 Windows 候选包自测

成功候选 artifact 的 `START_HERE.md` 是另一台设备的入口。手工路径只需 PowerShell；辅助路径需要 Python/UIA，不依赖 Flutter、Git、Visual Studio。`Start-SelfTest.ps1` 只是本地 Python 入口包装，不更改执行策略。

`windows_self_test.py check/run/report` 校验来源、MSIX/CER/实际 EXE hash，run 默认各执行一次 single_window/alt_f4_main，采集截图、日志、原始构建报告与人工结果模板，report 重新汇总 HTML/JSON/ZIP。600 秒总时限、单独的新输出目录、明确的设备声明和 PASS/FAIL/BLOCKED/待人工状态避免结果混淆。签名信任、安装、卸载和升级不自动执行。

catalog 的 `windows-self-test` 为安装包人工/辅助专项登记，按同包说明运行；`windows-self-test-tests` 为跨主机 fixture 自测，不代表 Windows 实机通过。原 UIA 入口增加 observation 显式场景，三个连续截图和最新控件查询点击用于诊断；默认仅运行一轮单窗口与 Alt+F4。多窗口及多轮测试须显式选择。

```bash
python3 tool/automation.py run --platform local --case windows-self-test-tests --case windows-log-tests --output /tmp/forge-self-test-tools
```

工作流本次只扩展候选包附带文件、来源记录和相关触发路径，未改变质量门禁、宿主 smoke 命令、通过标准或发布权限。
