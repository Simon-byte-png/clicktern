# Clicktern

[English](README.md)

**Clicktern** 是一个基于 macOS 原生辅助功能接口（Accessibility API / `AXUIElement`）、SwiftUI 和 AppKit 开发的实景软件引导引擎，零第三方依赖。

看视频教程或翻长文档时，人总要在教程窗口和真实软件之间反复切屏。Clicktern 的做法很简单：把引导面板稳稳停靠在目标软件窗口**外侧**，只在真实窗口里画一个可点击穿透的绿色高亮框，等它亲眼读到界面真的发生了变化，再自动跳到下一步。

Clicktern v1.0.0 当前内置 **5 门 WorkBuddy 5.13.1（中文 macOS 版）交互实操课（共 39 步）**，底层的声明式 JSON 引导引擎也可以适配到其他 macOS 原生或 Electron 应用。

---

## 为什么做成现在这样

做桌面端软件引导最容易撞上两堵墙：一是悬浮气泡老挡着侧栏、弹层和按钮，二是目标软件一发新版，选择器失效就得重新编译打包、让用户重装并重开系统权限。Clicktern 围绕这两个痛点做了三项取舍：

1. **右侧外部停靠，真正 0 挡路**：1.0.0 不再把气泡叠在按钮旁边，而是把宽 276 pt 的原生毛玻璃面板停靠在目标软件窗口**右侧外部**（右侧放不下就停靠在左侧外部）。如果目标窗口占满宽屏，Clicktern 会在开课时通过辅助功能接口做一次轻柔让位（保证目标窗口仍不窄于 840 pt）；只有在原生全屏或极窄屏幕上，才会退回窗口内右上角安全区。软件内部只保留一个 4 px、鼠标完全穿透（`ignoresMouseEvents = true`）的绿色框，不抢点击、不挡下拉菜单。
2. **声明式 JSON 课程 + SHA-256 热更新**：课程规则全部写成纯 JSON 数据（控件选择器、完成条件、示例文本与人工确认项），不能执行脚本，也不会替你点按钮。目标软件改版后，用户只需要在首页点一下「检查课程更新」，Clicktern 就会从 GitHub Pages 拉取带 SHA-256 校验码的新课程 JSON，写入本机 `VerifiedCourses` 目录，无需重装应用，也不用重新勾选 macOS 辅助功能权限。
3. **纯本地运行，不收密钥，自带应用白名单**：不需要填任何大模型 API Key，不需要注册账号，也没有后台服务器。界面识别全程在你的 Mac 内存中完成，唯一的外联动作是手动点「检查课程更新」时拉取静态课程清单。同时，程序内置了目标应用白名单与 Apple 代码签名校验（`SecRequirement`），防止外部课程文件把 Clicktern 引向浏览器、密码管理器等无关软件。

---

## 内置五门 WorkBuddy 5.13.1 实操课

五门课全部直接在你本机的 WorkBuddy 窗口里跟练，每门课独立保存进度，随时可以暂停、跳过或重练：

| 序号 | 课程 ID | 课程名 | 步骤数 | 练习内容 |
|---|---|---|---|---|
| 1 | `workbuddy-basics` | 第一课 · 用好聊天框 | 10 步 | 新建练习分组、切换本地文件夹工作区、亲手打开 `@` 引用菜单与 `/` 技能指令、了解 `/goal` 目标模式、上传附件入口、仅问答模式、切换模型与权限设置 |
| 2 | `workbuddy-assistants` | 第二课 · 助理 | 4 步 | 进入本地助理对话页、打开助理配置、浏览手机远程派活渠道（微信/QQ/飞书/钉钉/企微同步）、了解上下文自动截断设置 |
| 3 | `workbuddy-tools` | 第三课 · 专家、技能和连接器 | 7 步 | 用职业搜「专家」、用动作词搜「技能」、用常用软件名搜「连接器」，看清各自需要的材料和产出形式 |
| 4 | `workbuddy-schedules-library` | 第四课 · 定时任务和资料库 | 11 步 | 往资料库上传并搜回文件带进任务、新建定时周报计划、查看运行记录与手机推送设置 |
| 5 | `workbuddy-discover` | 第五课 · 发现与新建应用 | 7 步 | 在灵感社区看成品预览、进入「应用·网站」生成自己的小工具，并在实时预览里点通交互 |

---

## 核心架构

全项目直接由系统 `swiftc`（Swift 5，macOS 14.0+，`arm64`）编译，只调用 Apple 原生框架（`AppKit`、`SwiftUI`、`ApplicationServices`、`CryptoKit`、`Security`、`ScreenCaptureKit`、`Vision`）。

```text
Sources/
├── App.swift                 # 非抢焦点 CoachPanel、鼠标穿透 HintDrawing 绿框层、
│                             # 菜单栏快捷召回、定时观察循环与 5 秒卡顿防死锁出口
├── CourseView.swift          # SwiftUI 伴侣面板，自动切换外侧清晰毛玻璃与内侧透明质感
├── Layout.swift              # 右侧/左侧外部停靠、宽屏单次轻柔让位、多显示器精准匹配
├── Observation.swift         # AXUIElement 控件树读取、Electron AXManualAccessibility 激活、
│                             # AXTextBlock 文本合并、系统选文件夹弹窗识别与窗口位置调整
├── Tutorial.swift            # 声明式 JSON 课程结构、选择器匹配引擎、
│                             # TutorialPacer 节拍防抖（至少展示 1.5 秒 + 连续两次新扫描）与书签
├── FeatureStepEvidence.swift # 多帧状态序列证据（核实真正建过分组、切换过本地文件夹）
├── CourseUpdater.swift       # HTTPS 更新源白名单 + CryptoKit SHA-256 校验 + 防降级原子写入
├── ProductSupport.swift      # 本机 WorkBuddy 查找与 Apple 签名团队校验
├── WorkBuddyInterface.swift  # 目标窗口与聊天输入区就绪检查
└── CustomerActions.swift     # 一键重置辅助功能权限（tccutil）、排查信息复制、触发热更新

CourseLab/workbuddy/explore/  # 随包发布的 5 门 WorkBuddy 课程 JSON
Packaging/                    # 图标生成、.pkg / .zip 打包与安装前旧权限清理脚本
Tests/                        # 布局、选择器、流程回放、热更新与打包自动化测试
```

> 说明：1.0.0 仓库中暂时保留了早期 LibreOffice Calc / TextEdit 原型的若干文件与夹具，用于保持 `./test.sh` 全量回归测试通过；它们不会出现在正式打包的 WorkBuddy 应用首页中。

---

## 安装与从源码构建

### 方式一：直接下载安装包

前往 [GitHub Releases](https://github.com/Simon-byte-png/clicktern/releases) 或 [Clicktern 官网](https://simon-byte-png.github.io/clicktern/) 下载最新 `.zip` 压缩包。

- **运行环境**：Apple 芯片 Mac（M1–M4）、macOS 14.0 及以上，且已在 `/Applications/WorkBuddy.app` 安装中文版 WorkBuddy。
- **首次放行说明**：开源社区构建尚未经过付费 Apple 开发者公证，解压后请**右键点击** `安装 Clicktern.pkg` 选择「打开」（或在「系统设置 → 隐私与安全性」底部点「仍要打开」）。装入 `/Applications` 后，也可以在终端执行一行命令解除隔离属性：

```sh
xattr -dr com.apple.quarantine "/Applications/Clicktern.app"
```

打开 Clicktern 后，按引导在「系统设置 → 隐私与安全性 → 辅助功能」勾选 Clicktern 即可。若升级后遇到权限开关已亮却识别不到，直接点面板里的「重置权限记录」再重新勾选一次。

### 方式二：从源码构建与测试

需要 macOS 14.0+ 和 Xcode Command Line Tools（`xcode-select --install`）。

```sh
# 1. 运行完整 Swift + Python 自动化测试
./test.sh

# 2. 构建本地开发版应用
# 输出位置：~/Library/Application Support/RealityCoach/Development/Clicktern 开发版.app
./build.sh

# 3. 打包可分发的五课 .pkg 与 .zip（输出到 dist/）
python3 Packaging/package.py pilot
```

如果本机正开着 WorkBuddy，还可以直接跑一次只读实机界面核对，检查当前窗口能读到哪些控件地标：

```sh
./build/explore-tests "$PWD" --live
```

---

## 如何写 JSON 课程 & 适配其他 macOS 应用

### 为 WorkBuddy 新增或更新课程（纯改 JSON，不写 Swift）

`CourseLab/workbuddy/explore/*.json` 全部采用 `schemaVersion: 2`。一个最小步骤示例：

```json
{
  "schemaVersion": 2,
  "revision": 2,
  "id": "workbuddy-example",
  "title": "示例课程",
  "summary": "用声明式选择器高亮并观察真实界面变化。",
  "bundleID": "com.tencent.workbuddy.mac",
  "appPath": "/Applications/WorkBuddy.app",
  "windowTitle": "WorkBuddy",
  "testedVersion": "按 WorkBuddy 5.13.1 中文版控件编写",
  "conversationFromStep": 1,
  "conversationMarker": {},
  "steps": [
    {
      "title": "打开 @ 引用菜单",
      "instruction": "点空白输入框，输入半角 @，看看可以引用哪些文件或助理。",
      "target": { "control": "composer", "enabled": true },
      "after": [
        { "kind": "exists", "selector": { "control": "composer", "enabled": true } }
      ],
      "conditions": [
        { "kind": "exists", "selector": { "domClasses": ["cr-trigger-search-panel"] } }
      ],
      "alternative": "切回英文输入法再输入 @。",
      "waiting": "等你打开 @ 候选菜单。"
    }
  ]
}
```

`TutorialSelector`（见 `Sources/Tutorial.swift`）支持的主要匹配字段：
- `roles`：macOS 辅助功能角色（如 `AXButton`、`AXTextArea`、`AXPopUpButton`、`AXStaticText`、`AXTextBlock`）
- `names`、`values`、`contains`、`excludes`、`placeholders`、`identifiers`、`domClasses`（适配 Electron 网页控件）
- `enabled`、`selected`、`valueNonempty`、`maxLength`、`last`，以及组合条件 `anyOf`
- 步骤推进控制：`conditions`（支持 `exists`、`absent`、`newTaskPage`、`emptyComposer`）、`after`（前置条件）、`confirmation`（需用户点击确认）、`optional`（选做可略过）、`requiresObservation`（必须观察到真实变化）

在本地改完 JSON 后，无需重新编译 Swift：先用 `./build.sh` 打过一次开发版，然后把改好的 JSON 复制到下面目录并重开开发版即可生效（本地文件的 `revision` 需不低于内置版本）：

```text
~/Library/Application Support/LibreOfficeCoach/Courses/
```

### 适配到其他任意 macOS 应用

出于安全边界，Clicktern 默认只允许读取白名单里的目标应用，避免外部课程文件越权读取你的浏览器或其他软件。但底层的控件读取（`Observation.swift`，已兼容原生 AppKit/SwiftUI 和 Electron 的 `AXManualAccessibility`）、外侧停靠布局（`Layout.swift`）、鼠标穿透绿框（`App.swift`）和课程解释器（`Tutorial.swift`）本身是通用的。

如果你想把 Clicktern 改造成 Cursor、VS Code、飞书、Figma 或任意 macOS 应用的实景引导工具，只需要三步：

1. 在 `Sources/Tutorial.swift` 的 `TutorialPack.validate()` 中放开或添加目标应用的 `bundleID`、`appPath` 与 `windowTitle`。
2. 在 `Sources/ProductSupport.swift` 的 `SetupState` 中替换为目标应用的查找逻辑（以及可选的代码签名团队校验）。
3. 参照上述格式编写该应用的声明式 JSON 课程，并用 `./test.sh` 验证。

完整贡献步骤请见 [CONTRIBUTING.md](CONTRIBUTING.md)。

---

## 隐私与数据边界

- **会读取什么**：开启辅助功能权限后，Clicktern 只在练习进行时于内存中读取目标软件窗口的控件角色、名称、坐标和可见文本，用来画绿框和判断步骤完成，不录屏、不记录键盘按键、不上传任何内容。
- **本机存了什么**：每门课的进度文件保存在 `~/Library/Application Support/LibreOfficeCoach/Exercises/`（沿用历史兼容目录名）。分组名称与文件夹选择只在内存中对比，不写入磁盘。
- **网络访问**：无埋点、无账号体系、无大模型调用。仅当你主动点击「检查课程更新」时，向 GitHub Pages 发起只读 HTTPS 请求拉取带 SHA-256 校验码的静态课程文件。
- **第三方软件额度**：在 WorkBuddy 中发消息、上传文件或生成应用，均按你自己的 WorkBuddy 账号和官方规则计费或消耗额度。

---

## 独立开源项目免责声明

Clicktern 是个人发起、基于 MIT 协议发布的独立开源项目，**与腾讯（Tencent）及 WorkBuddy 官方无任何隶属、合作、授权或背书关系**。文中出现的「WorkBuddy」及相关产品名称与商标均归其各自权利人所有，仅用于说明兼容目标与实操教学场景。

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。Copyright (c) 2026 Samuel Zhu.
