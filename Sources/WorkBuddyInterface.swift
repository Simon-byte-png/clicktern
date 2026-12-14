import Foundation

/// A readable chat is a prerequisite for checking an individual course step.
enum WorkBuddyInterface: Equatable {
    case checking, notRunning, noWindow, incomplete, noChatArea, noComposer, ambiguousComposer, noChatControls, recognized

    var message: String? {
        switch self {
        case .checking: return "正在检查 WorkBuddy 的任务窗口。"
        case .notRunning: return "请打开已安装的 WorkBuddy，再回到这次练习。"
        case .noWindow: return "请在 WorkBuddy 中打开任务窗口。如果窗口已最小化，先把它展开。"
        case .incomplete: return "任务窗口还没读全，稍后会自动再检查。"
        case .noChatArea: return "还没分清任务区和侧栏。请展开 WorkBuddy 的任务侧栏，再点「重新定位」。"
        case .ambiguousComposer: return "任务区出现了多个输入框。请关闭搜索或弹窗，再回到任务。"
        case .noComposer: return "没找到任务输入框。请打开 WorkBuddy 的任务页。"
        case .noChatControls: return "请回到 WorkBuddy 的任务页。若已在任务页，点「重新定位」再找一次聊天控件。"
        case .recognized: return nil
        }
    }

    static func explore(_ observation: Observation, windowTitle: String) -> Self {
        guard observation.title == windowTitle, !observation.window.isEmpty else { return .noWindow }
        guard observation.complete && (observation.folderPanelOpen || !observation.items.isEmpty) else { return .incomplete }
        return .recognized
    }

    static func inspect(_ observation: Observation, windowTitle: String, hasExerciseMessage: Bool) -> Self {
        guard observation.title == windowTitle, !observation.window.isEmpty else { return .noWindow }
        guard observation.complete else { return .incomplete }
        guard let region = observation.contentRegion, !region.isEmpty else { return .noChatArea }
        let pane = observation.tutorialContent()
        let editors = pane.items.filter(WorkBuddyControls.isComposer)
        guard !editors.isEmpty else { return .noComposer }
        guard editors.count == 1 || WorkBuddyControls.onlyComposer(in: pane) != nil else { return .ambiguousComposer }
        if pane.items.contains(where: WorkBuddyControls.isSend) { return .recognized }
        // WorkBuddy can replace Send with Stop during a streamed reply. An earlier
        // exercise message also binds that pane to this course. Sidebar text alone
        // cannot qualify a settings/search screen as a chat.
        let stopNames = ["停止生成", "停止响应", "停止任务", "Stop generating"]
        if pane.items.contains(where: { item in
            item.role == "AXButton" && [item.title, item.detail].contains(where: stopNames.contains)
        }) { return .recognized }
        if hasExerciseMessage { return .recognized }
        let hasWelcome = pane.items.contains { item in
            ["AXHeading", "AXStaticText"].contains(item.role)
                && [item.title, item.value].contains {
                    $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "，", with: ",").hasPrefix("WorkBuddy,我帮你")
                }
        }
        if hasWelcome && observation.items.contains(where: WorkBuddyControls.isNewTask) { return .recognized }
        return .noChatControls
    }
}

struct WorkBuddyProcess: Equatable {
    let pid: pid_t
    let launched: Date?
}
