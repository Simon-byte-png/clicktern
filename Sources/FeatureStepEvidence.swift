import Foundation

enum WorkspacePracticeAction: String, Codable { case selectGroup, selectFolder }

/// Evidence of a sequence inside one WorkBuddy window. Names and picker state
/// stay in memory; the saved course records only which step was completed.
struct FeatureStepEvidence {
    private var run = ""
    private var index = -1
    private var armedAt: Date?
    private var baseline: String?
    private var typedGroup: String?
    private var sawGroupMenu = false
    private var sawGroupForm = false
    private var sawFolderPanel = false
    private var returnedAt: Date?
    private var lastSample: Date?
    private(set) var satisfied = false

    func proves(_ session: TutorialSession) -> Bool {
        run == session.run && index == session.index && satisfied
    }

    mutating func observe(_ o: Observation, session: TutorialSession, pack: TutorialPack) {
        guard pack.exploresInterface, pack.steps.indices.contains(session.index) else { return }
        if run != session.run || index != session.index {
            self = Self()
            run = session.run
            index = session.index
        }
        guard !satisfied, o.title == pack.windowTitle, o.complete, !o.window.isEmpty,
              lastSample.map({o.timestamp > $0}) ?? true else { return }
        lastSample = o.timestamp
        let step = pack.steps[index]
        let pane = o.featureWindow()
        let matches: (TutorialCondition) -> Bool = { $0.satisfied(in:o,run:session.run,wholeWindow:true) }
        if let after = step.after, armedAt == nil, after.allSatisfy(matches) { armedAt = o.timestamp }
        let armed = step.after == nil || armedAt.map { o.timestamp > $0 } == true
        guard let action = step.practiceAction else {
            if step.after != nil && armed && step.conditions.allSatisfy(matches) { satisfied = true }
            return
        }
        if action == .selectFolder && o.folderPanelOpen {
            if sawGroupMenu { sawFolderPanel = true; returnedAt = nil }
            return
        }
        let nameField = TutorialSelector(roles:["AXTextField","AXTextArea"],placeholders:["输入分组名称"])
        let field = action == .selectGroup ? nameField.find(in:pane,run:session.run) : nil
        if let field {
            sawGroupForm = true
            returnedAt = nil
            let value = field.value.trimmingCharacters(in:.whitespacesAndNewlines)
            typedGroup = value.isEmpty || value == field.placeholder ? nil : value
        }
        let inMenu = ["打开本地文件夹","选择本地文件夹"].contains { title in
            TutorialSelector(names:[title]).find(in:pane,run:session.run) != nil
        } && TutorialSelector(names:["新建分组"]).find(in:pane,run:session.run) != nil
        if inMenu && field == nil {
            sawGroupMenu = true
            sawGroupForm = false
            sawFolderPanel = false
            returnedAt = nil
            typedGroup = nil
        } else if field == nil && (sawGroupForm || sawFolderPanel) {
            // Electron can dismiss its sheet one frame before refreshing the toolbar.
            if returnedAt == nil { returnedAt = o.timestamp }
            if let returnedAt, o.timestamp.timeIntervalSince(returnedAt) > 3 {
                sawGroupForm = false
                sawFolderPanel = false
                sawGroupMenu = false
            }
        }
        let pickers = pane.items.filter(\.isWorkspacePicker)
        if pickers.count == 1, let label = Self.workspaceLabel(pickers[0]) {
            if baseline == nil { baseline = label }
            if let baseline, label != baseline, label != "选择分组", armed, step.conditions.allSatisfy(matches) {
                switch action {
                case .selectGroup:
                    // A fast paste and Return can fall between two AX snapshots.
                    // The actual creation form must close into a changed workspace.
                    if field == nil && sawGroupForm && (typedGroup.map { label.hasPrefix($0) } ?? true) { satisfied = true }
                case .selectFolder:
                    if sawFolderPanel { satisfied = true }
                }
            }
        }
    }

    private static func workspaceLabel(_ picker: UIItem) -> String? {
        for raw in [picker.title,picker.value,picker.detail.components(separatedBy:" · ").first ?? ""] {
            let label = raw.trimmingCharacters(in:.whitespacesAndNewlines)
            if !label.isEmpty { return label }
        }
        return nil
    }
}
