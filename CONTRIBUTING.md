# Contributing to Clicktern / 参与贡献指南

Thank you for helping keep Clicktern accurate as macOS apps evolve! Most contributions — adding a new lesson or fixing selectors after a WorkBuddy update — only require editing JSON files and running one local test command.

感谢参与 Clicktern 开源共建！绝大多数贡献（新增课程，或在 WorkBuddy 发新版后修复控件选择器）只需要改 JSON 文件并跑一遍本地校验命令，不需要改 Swift 代码。

---

## 1. Quick Start / 快速上手

Requirements / 环境要求: macOS 14.0+, Xcode Command Line Tools (`xcode-select --install`), Python 3.

```sh
git clone https://github.com/Simon-byte-png/clicktern.git
cd clicktern
./test.sh
```

Make sure `./test.sh` exits with `0` before making edits.  
动手修改前，先运行 `./test.sh` 确认基准测试全部通过。

---

## 2. Adapting to a New WorkBuddy Version / 适配新版 WorkBuddy

When WorkBuddy renames a button, moves a popover, or simplifies a flow:

1. **Locate the course JSON** under `CourseLab/workbuddy/explore/`:
   - `workbuddy-basics.json`
   - `workbuddy-assistants.json`
   - `workbuddy-tools.json`
   - `workbuddy-schedules-library.json`
   - `workbuddy-discover.json`
2. **Update the affected selectors** (`names`, `domClasses`, `placeholders`, `roles`, or `anyOf` fallbacks so both older and newer labels can match when possible).
3. **Bump `revision`** (e.g. `2` → `3`) whenever step order, step count, or completion meaning changes, and update `testedVersion` (e.g. `"按 WorkBuddy 5.14.0 中文版控件编写"`).
4. **Test locally without rebuilding** (if you already ran `./build.sh`): copy the updated JSON into `~/Library/Application Support/LibreOfficeCoach/Courses/` and relaunch `Clicktern 开发版.app` to walk through the modified steps in real WorkBuddy.
5. **Run automated checks**:
   ```sh
   ./test.sh
   # Optional: read-only check against your live open WorkBuddy window
   ./build/explore-tests "$PWD" --live
   ```

当 WorkBuddy 改了按钮文案、弹层结构或页面流程时：
1. 在 `CourseLab/workbuddy/explore/` 找到对应课程 JSON。
2. 更新对应步骤的选择器（优先用 `names` 数组或 `anyOf` 兼容新旧文案，减少破坏老版本用户的概率）。
3. 如果步骤数量、顺序或完成判定有实质变化，将 `revision` 加 1，并同步更新 `testedVersion`。
4. 跑 `./build.sh` 生成开发版后，可直接把改好的 JSON 复制到 `~/Library/Application Support/LibreOfficeCoach/Courses/` 重开应用实测，无需每次重编译。
5. 提交前务必跑通 `./test.sh`（本机开着 WorkBuddy 时建议再跑 `./build/explore-tests "$PWD" --live`）。

---

## 3. Adding a New JSON Course / 新增一门 JSON 课程

Follow `schemaVersion: 2` (see `CourseLab/workbuddy/explore/workbuddy-basics.json` as a full reference):

- **Required top-level fields**: `schemaVersion` (`2`), `revision` (`>= 1`), `id` (unique kebab-case), `title`, `summary`, `bundleID`, `appPath`, `windowTitle`, `testedVersion`, `conversationFromStep` (must equal `steps.count` for `schemaVersion: 2`), `conversationMarker` (`{}`), `steps` (1–30 steps).
- **Required step fields**: `title`, `instruction`, `conditions` (non-empty array), `alternative` (fallback tip when stuck), `waiting` (status hint while waiting).
- **Optional step fields**: `target` (element highlighted by the green click-through frame), `after` (preconditions that must appear before `conditions` count), `confirmation` (button label when user verification is required), `optional` (`true` for skippable steps), `requiresObservation` (`true` when auto-observation is mandatory; cannot be combined with `optional: true`).
- **Safety rules**:
  - Keep all practice text and examples fictional — never include real personal names, emails, paths, tokens, or private chat excerpts.
  - Mark any step that spends user model quota or creates external side effects (e.g. sending a prompt, enabling push notifications, generating an app) with `"optional": true` or an explicit `"confirmation"` prompt.
- **Wire into packaging & tests** (if adding a new shipping course):
  - Add the course ID to `PILOT_COURSES` in `Packaging/package.py`.
  - Add replay assertions in `Tests/ExploreFlows/main.swift` (or `Tests/FeatureCourses.swift`) and verify with `./test.sh`.

新增课程请严格对齐 `schemaVersion: 2` 规范：
- 必填顶层字段：`schemaVersion`（`2`）、`revision`、`id`、`title`、`summary`、`bundleID`、`appPath`、`windowTitle`、`testedVersion`、`conversationFromStep`（等于 `steps.count`）、`conversationMarker`（`{}`）、`steps`（1–30 步）。
- 禁止在课程示例和文案中写入任何真实个人姓名、路径、邮箱、密钥或私人聊天内容。
- 凡会消耗用户账号额度或产生外部副作用的步骤（如发送消息、开启推送、生成应用），请设为 `"optional": true` 或要求人工 `"confirmation"`，并在说明里明确提醒用户。

---

## 4. Submitting a Pull Request / 提交 PR 清单

Before opening a PR, please check:

- [ ] `./test.sh` passes with 0 failures.
- [ ] Modified steps were walked through once in the real target app on macOS (mention your macOS version and WorkBuddy version in the PR description).
- [ ] No private screenshots, local paths (`/Users/...`), `dist/`, `build/`, or `.DS_Store` files are staged (`git status`).
- [ ] Commit messages briefly describe *what* changed and *which app version* it targets (e.g. `courses: update workbuddy-assistants selectors for WorkBuddy 5.14.0`).

提交 PR 前请核对：
- [ ] `./test.sh` 全部通过（0 失败）。
- [ ] 在真实 macOS 客户端走通了改动步骤，并在 PR 描述里写明测试时的 macOS 与 WorkBuddy 版本号。
- [ ] `git status` 中没有夹带私人截图、本机绝对路径、构建产物或 `.DS_Store`。
- [ ] 提交信息写清改了哪门课以及适配的目标版本号。
