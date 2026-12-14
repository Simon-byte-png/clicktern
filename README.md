# Clicktern

[中文版](README.zh-CN.md)

**Clicktern** is a native macOS live walkthrough engine built on the macOS Accessibility API (`AXUIElement`), SwiftUI, and AppKit — with zero third-party dependencies.

Instead of switching back and forth between tutorial videos, long docs, and the software you are trying to learn, Clicktern docks a clean companion panel *outside* the target window, draws a click-through green outline around the exact button or input to use, and advances automatically only when it observes the real UI state change.

Clicktern v1.0.0 ships with **5 hands-on courses (39 steps)** written and verified for **WorkBuddy 5.13.1 (Chinese macOS client)**, and its declarative JSON engine can be adapted to guide users through other native or Electron macOS apps.

---

## Why Clicktern Works This Way

Most desktop walkthrough prototypes run into two walls: floating tooltips block the very UI they are trying to explain, and every target-app update forces a full rebuild and re-authorization. Clicktern is designed specifically around those two problems:

1. **Zero-overlap external side docking**: Rather than pinning a card on top of buttons or popovers, Clicktern docks a 276 pt native frosted-glass panel cleanly *outside* the target window (right side first, then left). If a wide window fills the screen, Clicktern performs a single gentle AX resize/shift (keeping the target window at least 840 pt wide) to open a docking slot, and falls back to a safe interior corner only in native fullscreen or cramped displays. Inside the target app, only a 4 px click-through (`ignoresMouseEvents = true`) green outline appears.
2. **Declarative JSON courses with SHA-256 hot updates**: Courses are pure data — selectors, observable UI conditions, copyable examples, and explicit confirmation prompts. They cannot run scripts or click buttons for you. When WorkBuddy changes a button label or layout, users can click **Check for Course Updates** inside Clicktern to fetch SHA-256 verified JSON files from GitHub Pages without reinstalling the app or re-granting macOS Accessibility permission.
3. **Local-only privacy with strict app allowlisting**: Clicktern requires no LLM API key, no account, and no backend server. Accessibility tree inspection stays in memory on your Mac. The only network call is an opt-in, read-only HTTPS check for static course updates. To prevent a downloaded course file from inspecting unrelated apps (such as browsers or password managers), Clicktern enforces an explicit target-app allowlist and verifies the target process's Apple code signature.

---

## Built-in WorkBuddy 5.13.1 Courses

All five courses run directly inside your installed macOS WorkBuddy window and track progress independently:

| # | Course ID | Title (ZH) | Steps | What You Practice |
|---|---|---|---|---|
| 1 | `workbuddy-basics` | 第一课 · 用好聊天框 | 10 | Create a group, switch local workspace folder, trigger `@` context and `/` skill menus, explore `/goal`, attachments, Ask mode, model picker, and access permissions |
| 2 | `workbuddy-assistants` | 第二课 · 助理 | 4 | Open the local assistant view, inspect assistant settings, browse remote mobile channels (WeChat, QQ, Feishu, DingTalk, WeCom), and check context truncation controls |
| 3 | `workbuddy-tools` | 第三课 · 专家、技能和连接器 | 7 | Search Experts by role, Skills by action verb, and Connectors by tool name, and inspect their inputs and outputs |
| 4 | `workbuddy-schedules-library` | 第四课 · 定时任务和资料库 | 11 | Upload and retrieve a file from Library, attach it to a task, configure a recurring report schedule, and verify run history and push channels |
| 5 | `workbuddy-discover` | 第五课 · 发现与新建应用 | 7 | Browse Inspiration examples, inspect a live artifact preview, generate a small web app, and verify an interactive control |

---

## Architecture

Clicktern is compiled directly with `swiftc` (Swift 5, macOS 14.0+, `arm64`) using only Apple system frameworks (`AppKit`, `SwiftUI`, `ApplicationServices`, `CryptoKit`, `Security`, `ScreenCaptureKit`, `Vision`).

```text
Sources/
├── App.swift                 # Non-activating CoachPanel, click-through HintDrawing overlay,
│                             # menu bar status item, polling loop, 5-second escape hatch
├── CourseView.swift          # SwiftUI Inspector panel UI with adaptive frosted glass
├── Layout.swift              # External right/left docking, gentle window yield, multi-display matching
├── Observation.swift         # AXUIElement tree reader, Electron AXManualAccessibility support,
│                             # AXTextBlock coalescing, open-panel detection, gentle AX resize
├── Tutorial.swift            # Declarative JSON TutorialPack schema, selector matcher,
│                             # TutorialPacer debounce (1.5s floor + 2 fresh scans), session bookmarks
├── FeatureStepEvidence.swift # Stateful sequence evidence (group creation & local folder selection)
├── CourseUpdater.swift       # HTTPS allowlist + CryptoKit SHA-256 verification + atomic writes
├── ProductSupport.swift      # Installed WorkBuddy discovery & SecRequirement signature check
├── WorkBuddyInterface.swift  # Target window / chat readiness checks
└── CustomerActions.swift     # Permission reset (tccutil), diagnostics summary copy, manual update trigger

CourseLab/workbuddy/explore/  # Shipping JSON definitions for the 5 WorkBuddy courses
Packaging/                    # Icon generator, .pkg / .zip builder, preinstall TCC cleanup script
Tests/                        # Unit & replay test suites (layout, selectors, updater, packaging)
```

*(Note: A handful of early prototype files for LibreOffice Calc / TextEdit remain in `Sources/` and `fixtures/` in v1.0.0 to keep legacy regression tests green; they are not exposed in the shipping WorkBuddy app.)*

---

## Installation & Building from Source

### Option 1: Download Prebuilt macOS App

Download the latest `.zip` release from [GitHub Releases](https://github.com/Simon-byte-png/clicktern/releases) or the [Clicktern website](https://simon-byte-png.github.io/clicktern/).

- **Requirements**: Apple Silicon Mac (`M1`–`M4`), macOS 14.0+, and Chinese macOS WorkBuddy installed in `/Applications/WorkBuddy.app`.
- **First launch (unsigned open-source build)**: Because this community build is not notarized with a paid Apple Developer ID, right-click `安装 Clicktern.pkg` and choose **Open** (or allow it in **System Settings → Privacy & Security**). Alternatively, after installing to `/Applications`, clear the quarantine attribute in Terminal:

```sh
xattr -dr com.apple.quarantine "/Applications/Clicktern.app"
```

Then grant Clicktern permission in **System Settings → Privacy & Security → Accessibility**. If an upgrade ever leaves a stale permission entry, click **重置权限记录** (Reset Permission Record) in the Clicktern panel and re-enable the toggle.

### Option 2: Build and Test from Source

Requires macOS 14.0+ and Xcode Command Line Tools (`xcode-select --install`).

```sh
# 1. Run the full Swift + Python test suite
./test.sh

# 2. Build the local development app
# Output: ~/Library/Application Support/RealityCoach/Development/Clicktern 开发版.app
./build.sh

# 3. Build a distributable 5-course .pkg and .zip (output to dist/)
python3 Packaging/package.py pilot
```

You can also run a read-only live landmark check against your currently open WorkBuddy window:

```sh
./build/explore-tests "$PWD" --live
```

---

## Authoring Courses & Adapting to Other macOS Apps

### Writing or Updating a WorkBuddy Course (JSON Only)

Each course in `CourseLab/workbuddy/explore/*.json` follows `schemaVersion: 2`. A minimal step looks like this:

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

Key selector fields supported by `TutorialSelector` (`Sources/Tutorial.swift`):
- `roles`: macOS Accessibility roles (`AXButton`, `AXTextArea`, `AXPopUpButton`, `AXStaticText`, `AXTextBlock`, etc.)
- `names`, `values`, `contains`, `excludes`, `placeholders`, `identifiers`, `domClasses` (for Electron/web content)
- `enabled`, `selected`, `valueNonempty`, `maxLength`, `last`, and nested `anyOf`
- Step controls: `conditions` (`exists`, `absent`, `newTaskPage`, `emptyComposer`), `after` (precondition before observing completion), `confirmation` (explicit user click), `optional`, and `requiresObservation`

To test JSON edits locally without rebuilding the Swift binary, run `./build.sh` once and copy your edited JSON into:

```text
~/Library/Application Support/LibreOfficeCoach/Courses/
```

Relaunch the development app (local overrides require `revision >=` the bundled revision).

### Adapting the Engine to Another macOS App

By design, Clicktern ships with a strict security allowlist so untrusted course JSONs cannot inspect arbitrary applications on your Mac. The core Accessibility reader (`Observation.swift`), side-docking layout (`Layout.swift`), click-through overlay (`App.swift`), and step interpreter (`Tutorial.swift`) work on both native AppKit/SwiftUI apps and Electron apps (via `AXManualAccessibility`).

To adapt Clicktern for another macOS app (such as Cursor, VS Code, Feishu, or Figma):

1. Update the target allowlist in `TutorialPack.validate()` (`Sources/Tutorial.swift`) to accept your target app's `bundleID`, `appPath`, and `windowTitle`.
2. Update target app discovery and code-signature validation in `SetupState` (`Sources/ProductSupport.swift`).
3. Author a declarative JSON course pack matching your target app's Accessibility tree and verify it with `./test.sh`.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the contributor workflow.

---

## Privacy & Data Boundaries

- **What Clicktern reads**: Only the Accessibility tree (control roles, labels, coordinates, and visible text) of the designated target window while a lesson is active, kept in memory to place highlights and detect step completion.
- **What stays on your Mac**: Exercise progress JSON files are stored locally under `~/Library/Application Support/LibreOfficeCoach/Exercises/` (legacy compatible path). Group names and folder selections are compared in memory and never written to disk.
- **Network traffic**: Zero analytics, zero telemetry, zero LLM API calls. The only outbound request is when you manually click **Check for Course Updates**, which fetches static SHA-256 verified JSON files over HTTPS from GitHub Pages.
- **Third-party usage**: Sending messages, uploading files, or generating apps inside WorkBuddy uses your own WorkBuddy account and quota under WorkBuddy's own terms.

---

## Disclaimer

Clicktern is an independent open-source project released under the MIT License. It is **not affiliated with, endorsed by, sponsored by, or officially connected to Tencent or WorkBuddy**. "WorkBuddy" and all related product names and trademarks are the property of their respective owners and are referenced solely for compatibility and educational guidance.

---

## License

Released under the [MIT License](LICENSE). Copyright (c) 2026 Samuel Zhu.
