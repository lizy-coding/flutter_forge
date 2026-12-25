# 首页素材与 GitHub 设置

## 仓库展示建议

- **Description** — Interactive Flutter engineering lab with hands-on experiments in layout, async state, GPU rendering, G-code, platform APIs and generative UI.
- **Website** — https://lizy-coding.github.io/flutter_forge/
- **Topics** — `flutter` `dart` `flutter-desktop` `flutter-web` `flutter-examples` `interactive-learning` `flutter-gpu` `shader` `data-visualization` `gcode` `generative-ui` `a2ui` `cross-platform` `developer-tools`
- **Social preview** — [social.png](social.png)，1280 × 640。GitHub 的仓库社交预览需单独配置，合入 README 不会自动生效。

## 素材来源

| 文件 | 来源与用途 |
| --- | --- |
| [中文](banner.png) / [英文](banner-en.png) | 1600 × 640。沿用 [Forge A2 图标](../branding/forge-a2-glass/README.md)。右侧三层示意图从组件关系到布局和像素，属于品牌插画。 |
| [Stream](stream.gif) · [重建](rebuild.gif) · [布局](layout.gif) · [GenUI](genui.gif) · [解析](parser.gif) | 本地运行 GitHub v1.2.18 Web ZIP，使用独立的 Chromium 无头环境，900 × 628，中文。按操作步骤截取并设置停留时间，不用于性能测量。每组对应一个 *-result.png 静态结果。 |
| [空间视角](spatial.gif) | 取自[三维实验留档](../../docs/evidence/gcode_spatial_20261203/)，按视角切换展示真实画布区域。 |
| [跨平台对照](platforms.png) | 1600 × 900，组合 [macOS 对照实验](../../docs/evidence/gcode_topic_20261209/topic-comparison.png)、Web 解析结果与 Android V2338A 的 4017 俯视图。各图使用独立样例。未使用未核验的 Windows 截图。 |

## 更新时检查

1. 从发布 ZIP 启动本地 HTTP 服务，直接访问对应的哈希路由。Web 的布局实验切换松紧约束，Stream 按四次下一事件，GenUI 使用固定回放，不连接模型。
2. 检查图片不含账号、密钥、通知或私人路径。保留与动图等价的静态结果和文字说明。
3. 两份 README 一起更新，核对下载链接、平台计数和[学习地图](../../docs/LEARNING.md)。旧截图不能当作新版本真机验收。
