<div align="center">
  <img src="docs/assets/app-icon.png" width="112" alt="SuperPrompter 图标" />
  <h1>SuperPrompter · 超级提词器</h1>
  <p><strong>让眼神自然直视镜头，录屏全程隐身</strong></p>
  <p>OBS 窗口排除 · 眼位基准线 · 所见即所得多色标注 · Word &amp; Markdown · 声控滚动</p>
  <p>
    <a href="#从源码构建"><img alt="版本 v2.2.0" src="https://img.shields.io/badge/version-v2.2.0-34b69a?style=flat-square" /></a>
    <a href="#安装与运行"><img alt="macOS 13+" src="https://img.shields.io/badge/platform-macOS%2013%2B-1d6470?style=flat-square" /></a>
    <a href="Package.swift"><img alt="Swift 5.9+" src="https://img.shields.io/badge/Swift-5.9%2B-486bba?style=flat-square" /></a>
    <a href="#工作方式"><img alt="OBS 录屏隐身" src="https://img.shields.io/badge/OBS-录屏隐身-d48b38?style=flat-square" /></a>
  </p>
  <p>
    <a href="#安装与运行"><strong>获取 macOS 版本 →</strong></a>
    &nbsp;·&nbsp;
    <a href="#快速开始">快速开始</a>
    &nbsp;·&nbsp;
    <a href="#全局快捷键">全局快捷键</a>
  </p>
</div>

<p align="center">
  <img src="docs/assets/hero.svg" alt="SuperPrompter 超级提词器：自然直视镜头、录屏隐身、多色高亮与声控滚动" width="100%" />
</p>

<p align="center">
  <a href="#安装与运行"><strong>安装运行</strong></a> ·
  <a href="#功能一览">功能一览</a> ·
  <a href="#全局快捷键">快捷键</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#工作方式">工作方式</a> ·
  <a href="#常见问题">常见问题</a>
</p>

> **录屏隐身说明**：「排除屏幕采集」默认开启，同时作用于悬浮提词窗与稿件编辑窗（底层使用 AppKit `NSWindow.sharingType = .none`）。本机已通过 macOS 27.2.1 与 OBS 32.1.2（macOS 屏幕采集 → 显示器采集）实测验证；系统或录屏软件升级后，建议先用测试稿试录 5 秒复验。

## 安装与运行

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>直接安装运行</h3>
      <p>适用于 macOS 13+（Apple Silicon / Intel）</p>
      <p>将打包生成的 <code>超级提词器.app</code> 放入 <code>/Applications</code> 目录，即可在访达、启动台或聚焦搜索中打开。</p>
      <p>所有稿件与设置保存在本机，无需联网、无需账号。</p>
    </td>
    <td width="50%" valign="top">
      <h3>从源码一键构建安装</h3>
      <p>仅需系统自带的 Xcode Command Line Tools</p>
      <p>运行 <code>./scripts/build-app.sh</code> 即可完成 Release 编译、生成应用图标、本地签名，并自动覆盖安装到 <code>/Applications/超级提词器.app</code>。</p>
      <p>支持传入自定义输出目录参数。</p>
    </td>
  </tr>
</table>

**首次打开：** 本地构建采用临时签名（ad-hoc），未提交 Apple 公证；如 macOS 提示来源未知，在访达中按住 Control 点按应用选择“打开”即可。只有主动开启「声控滚动」并开始播放或试音时，系统才会请求麦克风权限；未开启时完全不占用麦克风。

## 功能一览

| 悬浮提词窗 | 编辑与多色标重点 | 多稿件与格式导入 | 节奏控制与硬件适配 |
| --- | --- | --- | --- |
| 眼位基准线与左右指针，首末行精准过线 | 「所见即所得」与「MD 源码」双视图互切 | 左侧稿件库：新建、置顶、搜索、复制、删除 | 60Hz / 120Hz `CADisplayLink` 帧同步滚动 |
| 上下边缘柔化渐隐与可调左右窄栏边距 | 6 色一键标色、荧光高亮与清除颜色，支持撤销 | 支持 Word（`.docx` / `.doc`）、Markdown、RTF、TXT | 声控滚动：开口自动滚，停顿自然缓停 |
| 一键贴合顶部摄像头居中，减少眼球扫视 | 底层统一保存标准 Markdown 颜色与高亮标签 | 导入 Word 自动保留重点颜色、高亮底色与标题 | 水平镜像 / 垂直翻转，兼容分光镜提词器 |
| 播放自动隐去顶部 HUD，底部章节进度拖拽 | 实时统计有效口播字/词数与口播/滚动双时长 | 支持多选导入、拖入窗口与访达「打开方式」 | 鼠标穿透模式与常驻菜单栏快捷控制台 |

### 写稿、标色、上镜，一条链路完成

<p align="center">
  <img src="docs/assets/workflow.svg" alt="Word 与 Markdown 稿件导入、双视图多色编辑、悬浮提词窗帧同步滚动与 OBS 录屏隔离架构" width="100%" />
</p>

### 配色主题与预设模式

| 配色主题 | 画面风格 | 适合场景 |
| --- | --- | --- |
| 经典暗黑 | 深墨黑底 + 纯白文字 + 青绿基准线 | 日常录课、口播，降低屏幕反光（默认） |
| 广电高对比 | 纯黑底 + 高对比琥珀黄字 | 演播室、眼镜防反光、远距离提词 |
| 护眼墨绿 | 深林绿底 + 柔和薄荷白字 | 长时间直播与长文稿录制 |
| 日间白纸 | 暖白纸底 + 炭黑文字 | 强光户外或白天桌面环境 |

## 全局快捷键

无论当前焦点在 OBS、Keynote、Zoom 还是浏览器中，以下全局快捷键均可直接生效：

| 全局快捷键 | 操作 | 说明 |
| --- | --- | --- |
| `⌥⌘P` | 显示 / 隐藏提词窗 | 随时呼出或收起悬浮窗 |
| `⌥⌘S` | 播放 / 暂停 | 倒计时期间按下可取消倒计时 |
| `⌥⌘R` | 回到开头 | 立即复位至第一行眼位基准线 |
| `⌥⌘↑` / `⌥⌘↓` | 实时加速 / 减速 | 每次调整 ±8 pt/s，不打断朗读 |
| `⌥⌘←` / `⌥⌘→` | 上一段 / 下一段 | 按 `#` 章节跳转；无章节时快退 / 快进约 4 秒 |
| `⌥⌘M` | 切换水平镜像 | 物理分光镜提词器一键镜像 |
| `⌥⌘L` | 切换鼠标穿透模式 | 开启后点击可穿透提词窗操作下层应用 |

## 快速开始

1. **导入或新建稿件**：在编辑器直接输入/粘贴，或点击「导入」/直接把 Word（`.docx` / `.doc`）、Markdown（`.md`）、`.txt` / `.rtf` 文件拖入窗口。
2. **标注重点与章节**：选中任意文字点击工具栏 **红 / 橙 / 黄 / 绿 / 蓝 / 紫** 圆点或 **「高亮」** 按钮直接上色；用 `# 标题` 划分可跳转章节，`【动作提示】` 区分非口播提示，`**重点**` 标出重音。
3. **贴合镜头并调优**：点击「显示提词窗」与顶部「贴合顶部摄像头居中」，按需调整字号、左右边距（收窄栏宽减少扫视）、基准线位置和滚动速度。
4. **开始录制**：按 `⌥⌘S` 启动倒计时并开始滚动；演示软件需要操作底层窗口时按 `⌥⌘L` 切入鼠标穿透，录制过程中可随时用 `⌥⌘↑/↓` 微调语速或用触控板/滚轮微调进度。

**标准 Markdown 标记速查**：编辑器在「所见即所得」模式下自动隐藏标签、直接变色；切到「MD 源码」或导出 `.md` 时，始终保留标准通用语法：

- 字体颜色：`<span style="color:#FF5A5F">重点红字</span>`、`<font color="green">绿色文字</font>`
- 荧光高亮：`<mark>高亮内容</mark>`、`==高亮内容==`
- 章节与提示：`# 一级章节`、`## 二级章节`、`【微笑停顿】`、`**加粗强调**`

## 工作方式

<details>
  <summary><strong>录屏排除与悬浮窗机制</strong></summary>

悬浮提词窗基于非激活 `NSPanel`（`canBecomeKey = false`）实现，置顶于全屏应用和所有桌面空间上方，点击窗内控制按钮也不会抢占 OBS、PPT 或代码编辑器的窗口焦点。开启「排除屏幕采集」后，编辑器窗口与提词窗均设置 `NSWindow.sharingType = .none`，并在切换时重新排序窗口以确保采集端立即生效。

</details>

<details>
  <summary><strong>双视图所见即所得与 Markdown 颜色编解码</strong></summary>

编辑区采用原生 `NSTextView` 封装，在「所见即所得」视图中通过自定义属性键追踪规范色值，并根据浅色/深色外观自适应文字对比度，避免误触中文拼音输入法候选框；内容变更时实时序列化为按行拆分的标准 `<span style="color:#...">` 与 `<mark>` Markdown。悬浮提词窗渲染与字数统计共用同一套解析器，自动隐藏原始标签并避免标签污染口播字数估算。

</details>

<details>
  <summary><strong>声控滚动与 Word 原生解析</strong></summary>

声控滚动基于 `AVAudioEngine` 本地计算麦克风实时 RMS 音量包络（不依赖云端、支持任意语种），检测到人声后快速平滑提速，静音超过约 0.65 秒防抖窗口后缓慢刹停，仅在播放或主动试音时启动音频输入。导入 `.docx` 时优先通过原生 XML 解析器读取 `word/document.xml`，保留 Word 标题层级（`Heading1`–`Heading4`）、重点字体色（`<w:color>`）与荧光笔底色（`<w:highlight>` / `<w:shd>`），同时过滤默认黑/白正文色并在异常文件上平滑回退至 AppKit 读取器。

</details>

## 从源码构建

需要 macOS 13+、Swift 5.9+ 与 Xcode Command Line Tools。

```sh
git clone http://10.10.10.100:3300/youzi/super-teleprompter.git
cd super-teleprompter

# 运行全部核心逻辑自检测试（107 项断言，无需完整 Xcode.app）
swift run SuperPrompterSelfTest

# 编译 Release 版本、生成图标、签名并安装到 /Applications/超级提词器.app
./scripts/build-app.sh
```

脚本默认直接覆盖安装到 `/Applications/超级提词器.app` 并刷新 LaunchServices 注册，不会在项目内产生多余副本；如需导出到指定目录，可执行 `./scripts/build-app.sh /path/to/dir`。

## 项目结构

| 路径 | 说明 |
| --- | --- |
| [Sources/SuperPrompterCore/Models.swift](Sources/SuperPrompterCore/Models.swift) | 稿件模型、4 套主题配色与偏好配置（含 1.0 自动迁移） |
| [Sources/SuperPrompterCore/ScriptColorCodec.swift](Sources/SuperPrompterCore/ScriptColorCodec.swift) | 标准 Markdown 颜色/高亮标签解析、序列化与明暗对比度适配 |
| [Sources/SuperPrompterCore/ScriptEngine.swift](Sources/SuperPrompterCore/ScriptEngine.swift) | 提词窗富文本渲染引擎、章节提取与中英混排字数/时长统计 |
| [Sources/SuperPrompterCore/ScriptImporter.swift](Sources/SuperPrompterCore/ScriptImporter.swift) | 原生 `.docx` XML 解析器、`.doc`/`.rtf`/`.md` 多编码导入 |
| [Sources/SuperPrompterCore/ScriptStore.swift](Sources/SuperPrompterCore/ScriptStore.swift) | 本地多稿件 JSON 持久化存储与旧版稿件无损迁移 |
| [Sources/SuperPrompter/PromptPanel.swift](Sources/SuperPrompter/PromptPanel.swift) | 悬浮提词窗、眼位引导带、边缘渐隐、镜像翻转与帧同步滚动 |
| [Sources/SuperPrompter/ScriptEditorView.swift](Sources/SuperPrompter/ScriptEditorView.swift) | 原生 `NSTextView` 双视图（所见即所得 / MD 源码）编辑器 |
| [Sources/SuperPrompter/EditorView.swift](Sources/SuperPrompter/EditorView.swift) | 三栏工作室界面、多色标注栏与右侧设置面板 |
| [Sources/SuperPrompter/VoiceGate.swift](Sources/SuperPrompter/VoiceGate.swift) | 本地麦克风音量门限检测与平滑防抖声控模块 |
| [Sources/SuperPrompter/StatusBarController.swift](Sources/SuperPrompter/StatusBarController.swift) | macOS 菜单栏常驻控制图标与快捷菜单 |
| [Tests/SuperPrompterSelfTest/main.swift](Tests/SuperPrompterSelfTest/main.swift) | 零依赖核心自检套件（命令行工具即可直接运行） |
| [TODO.md](TODO.md) | 1.0 至 2.2 完整功能演进记录 |

## 常见问题

<details>
  <summary><strong>为什么在 OBS 里还是能看到提词窗？</strong></summary>

请先确认右侧「设备」面板中的「排除屏幕采集」已开启，并在 OBS 的「macOS 屏幕采集」源中选择 **「显示器采集」**（窗口级抓取或部分旧版第三方录屏工具可能忽略系统 `NSWindow.sharingType` 标记）。切换开关后建议录制一小段确认。

</details>

<details>
  <summary><strong>标注颜色后导出的 .md 文件，在 Typora / Obsidian 里能正常显示吗？</strong></summary>

可以。底层保存和导出全部采用标准 HTML 颜色标签（`<span style="color:#...">` 与 `<mark>`），在 Typora、Obsidian、VS Code Markdown 预览等工具中都能正常变色和高亮；反之，从这些工具导入带 `<span ...>`、`<font color="...">`、`<mark>` 或 `==高亮==` 的 `.md` 文件也能直接识别并变色。

</details>

<details>
  <summary><strong>声控滚动会一直开启麦克风吗？</strong></summary>

不会。麦克风音频流仅在「声控滚动」开启 **且** 提词窗正在播放（或你在设置里点击了「测试麦克风」）时启动；一旦暂停、停止、隐藏提词窗或关闭开关，音频采集会立即停止，不会在后台常驻占用麦克风。

</details>

<details>
  <summary><strong>开启鼠标穿透后，提词窗点不动了怎么关闭？</strong></summary>

鼠标穿透开启后点击会直接穿过提词窗落到下层窗口，此时可以通过任意一种方式退出：按全局快捷键 `⌥⌘L`、点击右上角系统菜单栏中的「超级提词器」图标取消勾选「鼠标穿透模式」，或在主编辑窗口底部状态栏点击「退出」。下次重启软件时也会自动重置为非穿透状态。

</details>

## 参与贡献

欢迎通过 Issues 报告问题、通过 Pull Request 提交改进。反馈问题时请附带 macOS 版本、芯片型号、录屏软件（如 OBS 版本）与复现步骤；提交代码前请运行 `swift run SuperPrompterSelfTest` 确认核心自检全部通过。

<p align="center">
  <a href="#superprompter--超级提词器"><strong>回到顶部 ↑</strong></a>
  &nbsp;·&nbsp;
  <a href="TODO.md">查看迭代记录</a>
</p>
