import AppKit
import SwiftUI

/// Always-active behind-window translucency that adapts cleanly between crisp external Inspector glass
/// (when docked outside WorkBuddy with zero overlap) and lighter HUD glass (in rare overlap fallback).
private struct LiveTranslucentBackdrop: NSViewRepresentable {
    var isOutside: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = isOutside ? .popover : .hudWindow
        view.state = .active
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.blendingMode = .behindWindow
        let desired: NSVisualEffectView.Material = isOutside ? .popover : .hudWindow
        if nsView.material != desired { nsView.material = desired }
        nsView.state = .active
    }
}

/// Keeps the primary CTA vividly blue even in a non-activating floating panel so enabled vs disabled is unmistakable.
private struct VibrantPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(isEnabled ? Color.white : Color.black.opacity(0.38))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isEnabled
                          ? Color(red: 0.06, green: 0.45, blue: 0.96).opacity(configuration.isPressed ? 0.82 : 1.0)
                          : Color.black.opacity(0.08))
            )
    }
}

/// External side-docked native Inspector companion with zero UI overlap and click-through green highlights.
struct CoachView: View {
    static let panelWidth: CGFloat = 276
    @ObservedObject var model: CoachModel

    private var isHome: Bool { model.showingHome || !model.started }
    private var crispSurface: Bool { isHome || model.isDockedOutside || model.showHelp || !model.trusted }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !model.collapsed {
                ViewThatFits(in: .vertical) {
                    content.fixedSize(horizontal: false, vertical: true)
                    ScrollView { content }.frame(height: 320)
                }
                .frame(maxHeight: 320)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: Self.panelWidth, alignment: .leading)
        .background {
            ZStack {
                LiveTranslucentBackdrop(isOutside: crispSurface)
                Color.white.opacity(crispSurface ? 0.62 : (model.hovering ? 0.44 : 0.14))
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.black.opacity(crispSurface ? 0.12 : (model.hovering ? 0.14 : 0.08)), lineWidth: 0.75)
        }
        .onHover { inside in
            model.hovering = inside
            model.onHoverChanged?(inside)
        }
        .preferredColorScheme(.light)
    }

    private var header: some View {
        HStack(spacing: 6) {
            if isHome {
                Label("Clicktern", systemImage: "sidebar.right")
                    .font(.subheadline.weight(.semibold))
                Text("v\(ProductInfo.current.version)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.black.opacity(0.06)))
            } else if let pack = model.tutorial {
                let number = min(model.guidance.number, pack.steps.count)
                Text(model.saved ? "练习完成" : "第 \(number) / \(pack.steps.count) 步")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            if model.collapsed {
                Button("展开") { model.collapsed = false; model.onUpdate?() }
                    .font(.caption.weight(.medium))
            } else {
                if !isHome && model.userDraggedPanel && !model.showHelp {
                    Button("停靠") { model.onRedockRequested?() }
                        .font(.caption.weight(.medium))
                        .help("回到 WorkBuddy 外侧停靠")
                }
                Button(model.showHelp ? "返回" : "遇到问题") {
                    model.showHelp.toggle()
                    model.pacer.reset()
                    model.onUpdate?()
                }
                .font(.caption.weight(.medium))
                .accessibilityIdentifier("coach-help")
                if isHome {
                    Button { NSApp.terminate(nil) } label: { Image(systemName: "xmark").font(.caption) }
                        .accessibilityLabel("退出 Clicktern")
                        .help("退出 Clicktern")
                }
            }
        }
        .buttonStyle(.link)
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.showHelp { help }
            else if isHome { home }
            else { lesson }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var home: some View {
        if model.homeCourses.isEmpty {
            Text("课程未载入，请重新安装 Clicktern。").font(.callout)
        } else {
            if model.homeCourses.count > 1 {
                Text("选一门课开练").font(.headline)
                Picker("选择课程", selection: Binding(get: { model.selectedLesson }, set: model.selectHomeCourse)) {
                    ForEach(model.homeCourses) { course in Text(course.title).tag(course.id) }
                }
                .labelsHidden().pickerStyle(.menu)
                .accessibilityIdentifier("workbuddy-course-picker")
            } else {
                Text(LessonCatalog.definition(model.selectedLesson).title).font(.headline)
            }
            Text(model.selectedLesson == CoachModel.firstWorkBuddyLesson
                 ? "用一份会议记录，写出待办清单和群公告。"
                 : LessonCatalog.definition(model.selectedLesson).summary)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.setup.canStart {
                setupProblem
            } else if !model.trusted {
                if let feedback = model.setupFeedback { Text(feedback).font(.caption) }
                permission
            } else {
                if let feedback = model.setupFeedback { Text(feedback).font(.caption) }
                if let session = model.tutorialSession, session.lesson == model.selectedLesson {
                    Button(session.complete ? "查看上次结果" : "从第 \(session.index + 1) 步继续", action: model.continueLesson)
                        .buttonStyle(VibrantPrimaryButtonStyle())
                    Button("新开一份练习", action: model.start).buttonStyle(.link).font(.caption)
                } else {
                    Button("开始练习", action: model.start)
                        .buttonStyle(VibrantPrimaryButtonStyle())
                }
            }
            if !model.status.isEmpty && model.status != model.setup.message && model.status != model.setupFeedback {
                Text(model.status).font(.caption).foregroundStyle(.secondary)
            }
            if let updateMsg = model.courseUpdateMessage {
                Text(updateMsg).font(.caption2).foregroundStyle(.secondary)
            }
            Button(model.checkingCourseUpdates ? "正在检查课程更新…" : "检查课程更新", action: model.checkCourseUpdates)
                .buttonStyle(.link)
                .font(.caption)
                .disabled(model.checkingCourseUpdates)
                .accessibilityIdentifier("check-course-updates")
        }
    }

    @ViewBuilder private var setupProblem: some View {
        Text(model.setupFeedback ?? model.setup.message).font(.caption)
        Button("重新检查", action: model.refreshSetup)
            .buttonStyle(VibrantPrimaryButtonStyle())
        if !model.setup.needsInstallation {
            HStack {
                Button("选择 WorkBuddy…", action: model.chooseWorkBuddy)
                Button("官方下载", action: model.openWorkBuddyDownloads)
            }.buttonStyle(.link).font(.caption)
        }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 7) {
            let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Clicktern"
            Text("在系统「辅助功能」开启「\(name)」，让侧栏识别按钮并高亮绿框。")
                .font(.caption)
            Button("打开辅助功能设置", action: model.permission)
                .buttonStyle(VibrantPrimaryButtonStyle())
            Button("开关已开却识别不到？重置权限记录", action: model.resetAccessibilityPermission)
                .buttonStyle(.link)
                .font(.caption)
                .accessibilityIdentifier("reset-accessibility-permission")
        }
    }

    @ViewBuilder private var lesson: some View {
        if !model.setup.canStart {
            setupProblem
        } else if !model.trusted {
            permission
        } else if model.paused {
            Text("练习已暂停").font(.subheadline.weight(.semibold))
            Button("继续练习") { setPaused(false) }
                .buttonStyle(VibrantPrimaryButtonStyle())
        } else if model.saved {
            Text(model.guidance.title).font(.headline)
            Text(model.guidance.instruction).font(.callout)
            Button("回到选课", action: goHome)
                .buttonStyle(VibrantPrimaryButtonStyle())
        } else if let issue = currentControlIssue ?? model.tutorialInterface.message {
            Text(issue).font(.callout)
            HStack(spacing: 8) {
                Button("回到 WorkBuddy", action: model.returnToExercise)
                    .buttonStyle(VibrantPrimaryButtonStyle())
                if model.stepTimedOut {
                    Button("跳过这一步") { model.skipCurrentStep() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        } else {
            stepContent
        }
        if model.tutorialStep?.optional == true, !model.paused, !model.saved,
           model.setup.canStart, model.trusted {
            Button("略过这一步", action: model.skipOptionalStep)
                .buttonStyle(.link)
                .font(.caption)
        }
        if !model.rescueMessage.isEmpty {
            Text(model.rescueMessage).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var stepContent: some View {
        let step = model.displayedStep
        let isReview = step?.confirmation != nil && model.guidance.number > (model.tutorial?.conversationFromStep ?? 0)
        if needsOriginalTask {
            Text(model.guidance.evidence).font(.callout)
        } else {
            if isReview, let expected = step?.resultExample {
                Text(model.guidance.title).font(.subheadline.weight(.semibold))
                Text(expected).font(.callout)
            } else {
                if !model.guidance.title.isEmpty {
                    Text(model.guidance.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                Text(model.guidance.instruction)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineSpacing(2.5)
            }
            if step?.action == "copy" {
                Button("复制练习材料", action: model.copyTutorialExample)
                    .buttonStyle(VibrantPrimaryButtonStyle())
            } else if let label = step?.confirmation {
                Button(label, action: model.confirmTutorial)
                    .buttonStyle(VibrantPrimaryButtonStyle())
                    .disabled(!model.canConfirmOrProceed)
            } else if model.stepTimedOut {
                Button("我已做完，下一步") { model.skipCurrentStep(method: "manual") }
                    .buttonStyle(VibrantPrimaryButtonStyle())
                    .accessibilityIdentifier("timeout-continue")
            }
        }
    }

    private var needsOriginalTask: Bool {
        guard let pack = model.tutorial, let session = model.tutorialSession,
              model.observation.title == pack.windowTitle, model.observation.complete,
              session.index >= pack.conversationFromStep else { return false }
        return !session.bound(to: model.observation, pack: pack)
    }

    private var currentControlIssue: String? {
        guard let session = model.tutorialSession, let pack = model.tutorial else { return nil }
        return session.controlIssue(in: model.observation, pack: pack)
    }

    /// Streamlined help menu: direct skip, pause, course switch, hide and quit.
    @ViewBuilder private var help: some View {
        if !isHome && !model.saved {
            Button("直接跳过这一步") {
                closeHelp()
                model.skipCurrentStep()
            }
            .buttonStyle(VibrantPrimaryButtonStyle())
            .accessibilityIdentifier("help-skip-step")
            HStack(spacing: 10) {
                Button(model.paused ? "继续练习" : "暂停练习") { closeHelp(); setPaused(!model.paused) }
                    .disabled(!model.setup.canStart)
                Button("回到右侧停靠") { closeHelp(); model.onRedockRequested?() }
                Button("选课", action: goHome)
            }
            .buttonStyle(.link)
            .font(.caption)
            Button("切回 WorkBuddy 窗口") { closeHelp(); model.returnToExercise() }
                .buttonStyle(.link)
                .font(.caption)
            Divider()
        } else {
            HStack(spacing: 10) {
                Button("使用说明") { model.openCustomerDocument("开始使用") }
                Button("隐私说明") { model.openCustomerDocument("隐私与数据") }
            }
            .buttonStyle(.link)
            .font(.caption)
        }
        HStack(spacing: 12) {
            Button("收起面板") { closeHelp(); model.collapsed = true; model.onUpdate?() }
            Button("退出 Clicktern") { NSApp.terminate(nil) }
        }
        .buttonStyle(.link)
        .font(.caption)
    }

    private func closeHelp() {
        model.showHelp = false
        model.showExample = false
        model.pacer.reset()
        model.onUpdate?()
    }

    private func goHome() {
        closeHelp()
        model.paused = true
        model.showingHome = true
        model.manualIndex = nil
        model.selectHomeCourse(model.selectedLesson)
        model.onUpdate?()
    }

    private func setPaused(_ paused: Bool) {
        model.paused = paused
        if !paused { model.resetStepTimer() }
        model.pacer.reset()
        model.refreshGuidance()
        model.onUpdate?()
    }
}
