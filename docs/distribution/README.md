# 分发与隐私管理

[当前总览](OVERVIEW.md)由 `catalog.json` 生成。日常只维护结构化台账，历史报告与原始 manifest 保留，不继续维护第二份当前状态表。优先 vivo、Microsoft Store；macOS、Web、GitHub 分发维持维护，小米暂缓新增发行。iOS 不登记虚假的就绪渠道。

## 归属与记录

- `profiles`：发行配置，描述平台、edition、网络边界、Dart define 与签名身份。模块入口仍由现有 module_registry/能力规则决定，不在此复制模块白名单。
- `artifacts`：冻结的包记录，关联版本、平台构建号、源 SHA、dirty、包 hash、签名身份及政策版本/hash。ID 一经登记不修改；重打包使用新 ID。产物与私密密钥不放入台账，签名仅记录公开指纹。
- `submissions`：渠道、产物、素材版本、原始材料证据和追加的 `observations`。审核与发布状态只在 observation 中记录，避免多份当前状态。
- observation 示例：`{"at":"2026-10-30T14:00:00+08:00","review":"in_review","publication":"not_published","evidence":["后台截图或报告路径"],"note":"只读核对"}`。新提交按登记顺序追加；渠道总览只展示最后登记提交的观察。真实观察后追加，不把构建或旧记录转换成后台状态。更正错误时追加新观察并说明原因，保留旧记录。
- 审核状态：`needs_verification/not_submitted/submitted/in_review/approved/rejected`；发布状态：`needs_verification/not_published/scheduled/published/withdrawn`。审核通过不等于上架。超过 7 天的后台观察显示待核对；按需核对，不额外建立周期监控。
- 政策链接核对后登记到渠道的 `policy_url`、`policy_url_verified_at`、`policy_url_policy_id`、`policy_url_text_sha256`；确认公开内容与所提交包的历史政策一致。当前源码政策不替代旧安装包政策。

当前整理仅依据本地清单。2026-10-30 Chrome 的 vivo 开发者首页显示未登录，未进入应用后台，2006 的实时审核和发布状态仍待核对。Microsoft Store 的正式身份、宿主验收、WACK、材料和提交分别取证；LocalTest 流水线不代表正式商店包。

## CI 暂存与人工验收

两条工作流先对事件 SHA 运行 quality，再检出通过质量门禁的提交和完整历史。构建前和暂存时都核对事件、quality 输出和 HEAD，拒绝脏源码或白名单外的未跟踪输入。通用工作流的 `release-assets` 只用于中间产物。

| 触发方式 | 构建前与上传前的命令（`node tool/release_metadata.js`） | 允许的产物 |
| --- | --- | --- |
| 通用工作流推送或手动选择稳定标签，独立 Android 手动选择同名标签并填入 `release_tag` | `verify` → `stage verified-release` | `verified-release/` 下的单个平台成品、`RELEASE_MANIFEST-<平台>.json` 和 `SHA256SUMS-<平台>` |
| 通用工作流手动选择分支 | `verify-preview` → `stage-preview preview-artifacts` | `preview-artifacts/` 下的 `FlutterForge-preview-…`、`PREVIEW_MANIFEST-<平台>.json` 和 `PREVIEW_SHA256SUMS-<平台>`，上传名以 `flutter_forge-preview-` 开头 |

正式候选要求 `refs/tags/vX.Y.Z` 与应用三段版本完全匹配，标签剥离后指向检出提交，且该提交属于 `origin/master` 的历史。手填标签不能把分支变成标签事件。预览要求对应的 `origin/<分支>` 仍指向事件提交，分支移动时须按新提交重新验收。

正式清单沿用 `flutter_forge.release_manifest.v1` 和 `<平台>-full`，标记 `artifact_kind=release_candidate`。预览使用 `flutter_forge.preview_manifest.v1` 和 `<平台>-preview`，标记 `artifact_kind=preview`、`tag=null`。两者均记录 `source_ref`、`source_sha` 和 `release_approved=false`。编译模式 `release` 不授予发布资格。禁止将预览改名或转入正式台账、冻结清单或 Release 入口。

每次变更门禁后须在获准的真实运行中逐项人工验收，保留 run、提交、文件哈希及复核人记录。

- [ ] 手动分支只产生四端 preview，独立 Android 拒绝分支及错误输入。确认正式分发入口不选取预览。
- [ ] 用包含新门禁的稳定标签复核 quality、事件、检出、标签目标与稳定分支归属。检查通用四端及独立 Android 的每组上传范围与文件哈希，核查失败任务未上传产物。
- [ ] 复核平台架构、版本、包属性及实际签名证据，单独记录真实宿主与设备结果。人工验收和发布授权分别确认，未完成前不得放行。

## Android 构建号与签名证据

独立工作流检查清单非空并复核 APK 的 SHA-256 后，只上传以下三个文件作为 Actions artifact。APP_VERSION 取 `node tool/release_metadata.js version` 的三段版本，省略 `+build`，清单中的 version 仍保留完整值。暂存成功不代表证书受信、真机验收或 GitHub Release 发布。

- `FlutterForge-${APP_VERSION}-android-arm64-v8a-debug.apk`
- `RELEASE_MANIFEST-android.json`
- `SHA256SUMS-android`

- `python3 tool/build_vivo_offline.py --check-only --version-code N` 只检查编号，不访问签名配置或商店。本地下界取台账、冻结清单和同应用非调试安装回执的最大值。回执要求整型正数、合法 SHA-256 且包哈希与装机哈希一致。缺少渠道数据时返回 2 和 `BLOCKED_CHANNEL_UNKNOWN`。传入独立核实的 `--channel-highest H` 后，N 必须同时高于两个下界。返回 0 仅表示 `NUMBER_ONLY`，不批准发布。未加 `--check-only` 的原入口仍是构建命令。
- `node tool/release_metadata.js inspect-android <apk>` 只读核对通用 CI 的 ARM64 Debug 拆包，要求包名匹配、版本名一致、最终号为 pubspec 基数加 2000，且唯一 ABI 为 arm64-v8a。精确号离线 Release 使用独立的 vivo 验收规则。退出 0 表示包属性与签名结构均验证通过，2 表示不匹配或证据不足；均不代表签名身份获信任。
- 通用 v1 清单继续保留 `build_mode` 和 `architecture` 作为目标。Android 的 `signing_intent` 表示预设用途，`signing` 为兼容展示字段；以 `android_verification` 的包属性、`package_status`、`signature_status` 和证书公开指纹为实测证据。工具不可用为 `unknown`，验证失败为 `unverified`，签名结构通过为 `verified`，`signer_trusted` 始终为 false。通用 stage 在任一检查未通过时拒绝写清单。旧清单缺少这些证据时不能据其签名文字推断信任。正式证书比对、渠道核对和真机验收仍须单独完成。

## 常用操作

```bash
# 同步并检查两版政策、不可变快照、Dart 常量与公开 HTML
python3 tool/privacy_policy.py
python3 tool/export_privacy.py --check
python3 tool/export_offline_privacy.py --check

# 台账检查与生成总览（均无远程操作）
python3 tool/distribution.py validate
python3 tool/distribution.py generate
python3 tool/distribution.py check

# 对已登记包生成审核材料 JSON 和缺口清单；输出目录必须不存在
python3 tool/distribution.py prepare --channel vivo --artifact-id vivo-1.2.10-2006 --output /tmp/forge-vivo-review

# 新构建完成后，核对实际文件 hash 并导入构建报告，追加冻结记录
python3 tool/distribution.py register --profile android-offline --artifact-id vivo-1.2.11-2007 --manifest .release/vivo/1.2.11/offline-2007/manifest.json --artifact .release/vivo/1.2.11/offline-2007/FlutterForge-1.2.11-2007-arm64-offline-release.apk
```

`prepare`：0 表示材料已整理供复核，2 表示存在明确缺口，1 表示输入/台账错误。`prepared_for_review` 不代表商店验收通过或获得提交授权。商店准备需符合渠道的包格式与身份/签名、真实宿主证据、已核对的公开政策链接和素材版本；完整专项仍按对应商店清单执行。

`register` 支持 vivo 离线构建 manifest、Windows MSIX result 与既有 GitHub release manifest。导入验证文件 hash、配置、版本及政策绑定；它不是第二套 APK/MSIX 验收器，必须保存原构建工具的验证证据。旧 manifest 没有政策绑定时保持未知，不能填入当前版本冒充包内政策。原始本地文件可能不随 clone 分发，缺失时准备工具明确阻塞。

## 构建和发布边界

- vivo 构建使用 `tool/build_vivo_offline.py --version-code <最终versionCode>`。候选编号须超过上文列出的本地下界，并在交付前核实渠道最高号。构建后核对实际编号、包名、版本、唯一 ARM64 架构和证书指纹，拒绝可调试包及含 INTERNET 权限的包。每个构建号写入新目录，旧 `--build-number` 参数不再接受。
- Windows Store 工具在新 result 中附带政策绑定。正式身份 MSIX 可由商店在提交过程中签名，不误套侧载签名要求，依据 [Microsoft 官方说明](https://learn.microsoft.com/en-us/windows/msix/package/sign-msix-package-guide)。`preview`、`LocalTest`、正式未签名候选及实际提交分别记录；导入 LocalTest 不使其具备商店就绪资格。
- 通用四端的新 manifest 记录 `distribution_profile` 和 `policy_binding`。Android 另按上文记录包属性和实际签名验证结果。历史 manifest 不改写。Windows MSIX 构建号记录实际包版本；同一产品版本重做正式 Store 包时，必须核对商店版本规则后选择递增包版本，不把 Flutter `+build` 当成已自动映射。
- 新渠道提交分配独立 ID；商店文案、截图等变更增加素材版本。重打包增加产物记录，提交记录仍指向当时的产物。
- 仓库 CI 继续只构建暂存产物；GitHub Release 经 Agent Hub `release-plan` / `release-run --execute`。提交审核、发布、撤回均需明确授权；不默认设置审核通过立即发布。已有后台设置必须据实记录，本工具不修改它。
- 历史 `tag: null` 清单缺少正式来源证明，不能凭旧暂存记录放行。台账登记不会自动部署政策网页或更新已分发应用。

## 专项验证

```bash
python3 tool/distribution_test.py
python3 tool/windows_store_test.py
python3 tool/automation.py run --platform local --case distribution-tests --output /tmp/forge-distribution-tests
```

Widget/逻辑测试覆盖政策展开、360px 阅读、清除最近访问及并发写入顺序；完整质量门禁仍执行 `bash tool/quality_gate.sh`。真实 Android/Windows 包和商店审核不由这些测试代替。
