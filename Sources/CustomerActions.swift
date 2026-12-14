import AppKit
import ApplicationServices
import UniformTypeIdentifiers

extension CoachModel {
    func openWorkBuddyDownloads(){NSWorkspace.shared.open(URL(string:"https://www.codebuddy.cn/docs/workbuddy/Download-History")!)}
    func resetAccessibilityPermission() {
        guard !setup.needsInstallation else { status = setup.message; onUpdate?(); return }
        if let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = ["reset", "Accessibility", bundleID]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try? task.run()
            task.waitUntilExit()
        }
        permission()
        status = "已清除旧版权限记录。请在刚打开的「辅助功能」里重新勾选 Clicktern。"
        onUpdate?()
    }
    func checkCourseUpdates() {
        guard !checkingCourseUpdates else { return }
        checkingCourseUpdates = true
        courseUpdateMessage = "正在检查课程更新…"
        onUpdate?()
        let existing = Dictionary(uniqueKeysWithValues: TutorialLibrary.load().map { ($0.id, $0) })
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = CourseUpdater.apply(existingPacks: existing, fetch: CourseUpdater.fetchLive)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.checkingCourseUpdates = false
                if case .updated = outcome { self.reloadCourses() }
                self.courseUpdateMessage = outcome.message
                self.onUpdate?()
            }
        }
    }
    func inspectSetup() {
        lastSetupCheck = Date()
        let fresh = SetupState.inspect()
        if fresh != setup {
            if status == setup.message { status = "" }
            setup = fresh
            invalidateTutorialObservation()
            setupFeedback = nil
        }
        trusted = AXIsProcessTrusted()
    }
    func refreshSetup() {
        inspectSetup()
        let time = lastSetupCheck.formatted(date: .omitted, time: .standard)
        setupFeedback = "\(time) 已检查。\(setup.message)"
        onUpdate?()
    }
    func chooseWorkBuddy() {
        let panel = NSOpenPanel()
        panel.title = "选择已安装的 WorkBuddy"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowsMultipleSelection = false
        panel.prompt = "选择"
        let complete: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            let selected = SetupState.inspect(candidates: [url])
            guard let path = selected.workBuddyURL?.path else {
                self.setupFeedback = selected.workBuddyOnInstallImage ? selected.message : "请选择腾讯官方的 WorkBuddy 应用。"
                self.onUpdate?()
                return
            }
            UserDefaults.standard.set(path, forKey: SetupState.preferredPathKey)
            self.refreshSetup()
        }
        if let owner = NSApp.windows.first(where: { $0 is CoachPanel && $0.isVisible }) {
            panel.beginSheetModal(for: owner, completionHandler: complete)
        } else {
            panel.begin(completionHandler: complete)
        }
    }
    func openCustomerDocument(_ name:String){
        guard let url=Bundle.main.url(forResource:name,withExtension:"html",subdirectory:"Help") else {status="说明文件缺失，请重新下载安装包。";return}
        NSWorkspace.shared.open(url)
    }
    func contactSupport(){
        guard let url=URL(string:ProductInfo.current.supportURL),["https","mailto"].contains(url.scheme) else {status="此开源版本未配置外部链接，请前往 GitHub 仓库提交 Issue。";return}
        NSWorkspace.shared.open(url)
    }
    @discardableResult func copySupportSummary() -> Bool {
        let step = tutorialSession.map { $0.complete ? "已完成" : String($0.index + 1) } ?? "未开始"
        let detection: String
        if let release = setup.release {
            let record = ProductInfo.current.record(for: release.version)
            detection = "\(release.version)（构建 \(release.build ?? "未提供")，\(record.rawValue)）"
        } else { detection = setup.workBuddyOnInstallImage ? "安装镜像" : "未找到" }
        let text = """
        Clicktern \(ProductInfo.current.version)（开源版，构建 \(ProductInfo.current.build)）
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        WorkBuddy \(detection)
        辅助功能：\(trusted ? "已开启" : "未开启")
        课程：\(selectedLesson)
        步骤：\(step)
        暂停：\(paused ? "是" : "否")
        界面检查：\(diagnosticStatus)
        """
        NSPasteboard.general.clearContents()
        let copied = NSPasteboard.general.setString(text, forType: .string)
        status = copied ? "已复制排查信息。" : "复制失败，请重试。"
        return copied
    }
}
