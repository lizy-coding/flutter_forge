# Flutter Forge 开发指南

仓库根目录是 Pub Workspace 容器；应用位于 `apps/flutter_forge`。依赖解析、生成与完整门禁从根目录执行，运行应用和应用定向测试从 App 目录执行。

## 工具链

| 组件 | 开发基线 | 来源 |
|---|---|---|
| Flutter | 3.50.0 | [`.fvmrc`](../.fvmrc) |
| Dart | 3.14.0 | 随上述 Flutter SDK |
| Node.js | 24 | [`.nvmrc`](../.nvmrc)，用于契约生成与工具测试 |

使用 FVM 时，在根目录执行 `fvm install`，并确保下述脚本调用的 `flutter`、`dart` 指向该 SDK。使用全局 SDK 时先核对 `flutter --version` 与 `dart --version`。原生平台还需对应 Xcode、Android SDK 或 Windows 构建环境，先运行 `flutter doctor -v` 核对目标平台。

`check_environment.sh` 检查命令是否存在并展示版本；可选平台 SDK 缺失只作提示。它不代替固定版本核对、构建或设备验收。

## 初始化与运行

以下从仓库根目录开始：

```bash
# 环境检查、依赖解析、启用现有 Git hooks、最小静态检查
PUB_HOSTED_URL=https://pub.dev bash tool/bootstrap.sh

# 应用入口；括号使后续命令仍在仓库根目录执行
(cd apps/flutter_forge && flutter run -d <device>)

# 提交前的完整门禁
PUB_HOSTED_URL=https://pub.dev bash tool/quality_gate.sh
```

自举脚本的最小检查允许 warning/info；完整门禁要求 bare `flutter analyze` 零 issue，并运行生成物、格式、workspace 与工具测试、模块测试存在性检查。自举成功不能代替完整门禁通过。

只需还原依赖时，在根目录执行 `PUB_HOSTED_URL=https://pub.dev flutter pub get --enforce-lockfile`，避免本机镜像配置改写锁文件来源。依赖变化时按实际修改更新并审查锁文件。

## 代码放在哪里

```text
flutter_forge/
├── pubspec.yaml                  workspace 容器与成员清单
├── apps/flutter_forge/
│   ├── lib/
│   │   ├── main.dart             应用入口
│   │   ├── app/                  启动、应用壳、导航与主题
│   │   ├── module_registry/      模块元数据、平台判定
│   │   ├── modules/              六类独立学习模块
│   │   ├── shared/               业务无关能力与教学组件
│   │   └── l10n/                 应用本地化资源
│   ├── test/                     应用单元与 Widget 测试
│   ├── integration_test/         显式专项与宿主集成
│   └── android/ macos/ windows/ web/  平台宿主
├── packages/                     可复用包，各自持有源码和测试
├── docs/                         指南、决策、计划和专项证据
└── tool/                         开发辅助、契约生成、验证与发布准备
```

新增或修改代码按职责选择位置：应用组装进入 `app/`；模块目录与路由事实进入注册生成源；教学实验进入对应 `modules/` 叶子目录；业务无关复用能力进入 `shared/`；平台能力经桥接包接入。模块之间禁止直接依赖，`shared/` 不反向依赖 `app/` 或 `modules/`。

内部包清单与职责见 [包索引](../packages/README.md)，当前模块见 [生成索引](../apps/flutter_forge/lib/AI_MODULE_INDEX.md)。机器契约中的 `lib/...` 路径以 `apps/flutter_forge` 为应用根目录解释；`packages/...` 路径相对仓库根目录。

本地 `.dart_tool/`、`build/`、`.local/`、`.release/` 和 IDE 缓存不代表源码布局。不要因目录存在就把它视为 workspace 成员，也不要为整理结构删除本机证据或用户配置。

## 修改与验证

1. 检查 `git status`，阅读 [Agent 规则](../AGENTS.md)与目标目录契约，保留已有改动。
2. 修改最小职责范围；逻辑变化补行为回归，教学 UI 变化补对应人工验收或截图说明。
3. 模块、依赖、路由、层级或支持声明变化时修改生成源，再执行 `bash tool/generate_harness_ai_analysis.sh`，不手改生成物。
4. 执行定向验证与完整门禁。宿主、GPU、外设验证按 [测试说明](TESTING.md)显式选择，分别记录证据。

| 目的 | 执行目录 | 命令 |
|---|---|---|
| 应用定向测试 | `apps/flutter_forge` | `flutter test test/<目标文件>.dart` |
| 成员包测试 | `packages/<包名>` | Flutter 包用 `flutter test`，纯 Dart 包用 `dart test` |
| workspace 全量测试 | 根目录 | `bash tool/test_all.sh` |
| 静态分析 | 根目录 | `flutter analyze` |
| 格式化 | 根目录 | `dart format .` |
| 开发辅助脚本回归 | 根目录 | `python3 tool/bootstrap_test.py` |
| 按需架构扫描 | 根目录 | `boundarylens scan apps/flutter_forge -c boundarylens.yaml` |

BoundaryLens 独立安装、按需使用，不是依赖解析、提交、CI 或发布的强制要求。更多命令与专项入口见 [工具索引](../tool/README.md)。

## 常见问题

- **找不到启动入口**：确认当前目录为 `apps/flutter_forge`，根目录只有 workspace 容器。
- **生成物漂移**：从根目录执行 `bash tool/generate_harness_ai_analysis.sh`，审查生成源及输出差异。
- **依赖解析失败**：先核对 SDK、包源与锁文件差异，再在根目录重新解析；保留原始错误，不先清理整仓缓存。
- **Git hooks 未生效**：根目录执行 `git config core.hooksPath .githooks`。

## 隐私与分发维护

政策文字统一维护在 `docs/privacy/policies.json`，由 `python3 tool/privacy_policy.py` 生成应用内常量、两版公开页面及不可变历史快照。原导出脚本继续兼容，支持 `--check`。政策变更需新版本 ID，见 [隐私维护](privacy/README.md)。

渠道、产物、政策绑定与后台状态见 [分发管理](distribution/README.md)和 [生成总览](distribution/OVERVIEW.md)。公开页面本地生成不代表已上线；部署后核对实际版本与 URL，再填写商店材料。

工具链升级后重新构建，正式分发依据新产物冻结 release plan；历史报告和已下载安装包保持原有工具链及主机范围。开发变更先进入 `dev`，`master` 仅通过来自 `dev` 的 PR 合入，发布流程见 [Agent 规则](../AGENTS.md)。
