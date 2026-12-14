import Foundation

func checkFeatureCourses(root: URL) throws {
    let directory = root.appendingPathComponent("CourseLab/workbuddy/explore")
    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    let packs = try files.filter { $0.pathExtension == "json" }.map {
        try JSONDecoder().decode(TutorialPack.self, from: Data(contentsOf: $0))
    }
    for pack in packs { try pack.validate() }
    check(Set(packs.map(\.id)) == Set(["workbuddy-basics","workbuddy-assistants","workbuddy-tools","workbuddy-schedules-library","workbuddy-discover"]), "all five selectable feature courses validate")
    guard let basics = packs.first(where: { $0.id == "workbuddy-basics" }),
          let group = basics.steps.firstIndex(where: { $0.practiceAction == .selectGroup }),
          let folder = basics.steps.firstIndex(where: { $0.practiceAction == .selectFolder }) else {
        check(false, "both mandatory workspace exercises are present")
        return
    }
    func picker(_ title: String) -> UIItem {
        var result = item(title, "", false, "AXPopUpButton")
        result.domClasses = ["cr-workspace-picker"]
        return result
    }
    func snapshot(_ items: [UIItem], _ seconds: Int, panel: Bool = false) -> Observation {
        var o = Observation()
        o.title = "WorkBuddy"
        o.complete = true
        o.window = CGRect(x: 0, y: 0, width: 1000, height: 600)
        o.items = items
        o.timestamp = Date(timeIntervalSince1970: TimeInterval(seconds))
        o.folderPanelOpen = panel
        return o
    }
    func replay(_ index: Int, _ frames: [Observation]) -> (TutorialSession,FeatureStepEvidence) {
        var session = TutorialSession(pack: basics)
        session.index = index
        var evidence = FeatureStepEvidence()
        for frame in frames { evidence.observe(frame, session: session, pack: basics) }
        return (session, evidence)
    }
    let original = picker("原来的分组")
    let newGroup = picker("测试分组")
    let menu = [original, item("新建分组", "", false, "AXButton"), item("选择本地文件夹", "", false, "AXButton")]
    var name = item("", "测试")
    name.placeholder = "输入分组名称"
    let baseline = snapshot([original], 0)
    let groupMenu = snapshot(menu, 1)
    let newGroupScreen = snapshot([newGroup], 4)
    let (groupSession, groupReceipt) = replay(group, [baseline, groupMenu, snapshot([original, name], 2), snapshot([original], 3), newGroupScreen])
    check(groupSession.ready(newGroupScreen, pack: basics, evidence: groupReceipt), "group form then changed toolbar accepts async refresh")
    let wrongName = replay(group, [baseline, groupMenu, snapshot([original, name], 2), snapshot([picker("其他")], 3)])
    check(!wrongName.1.proves(wrongName.0), "unrelated group name does not earn creation credit")
    let noForm = replay(group, [baseline, groupMenu, newGroupScreen])
    check(!noForm.1.proves(noForm.0), "switching an existing group isn't creating a group")
    let nativePanel = snapshot([], 2, panel: true)
    let folderScreen = snapshot([picker("另一个练习目录")], 4)
    let (folderSession, folderReceipt) = replay(folder, [baseline, groupMenu, nativePanel, snapshot([original], 3), folderScreen])
    check(folderSession.ready(folderScreen, pack: basics, evidence: folderReceipt), "native open dialog and changed workspace verify folder selection")
    for frames in [[baseline, groupMenu, folderScreen], [baseline, nativePanel, folderScreen],
                   [baseline, groupMenu, nativePanel, snapshot([original], 3), snapshot(menu, 4), snapshot([newGroup], 5)],
                   [baseline, groupMenu, nativePanel, snapshot([original], 3), snapshot([newGroup], 10)]] {
        let result = replay(folder, frames)
        check(!result.1.proves(result.0), "folder selection rejects unrelated or cancelled picker events")
    }
    check(!folderReceipt.proves(groupSession), "folder evidence cannot be reused for a different step or run")
    for index in [group, folder] + basics.steps.indices.filter({ basics.steps[$0].title.contains("@") || basics.steps[$0].title.contains("/") }) {
        var session = TutorialSession(pack: basics)
        session.index = index
        check(!session.confirmManually(pack: basics, expectedIndex: index) && !session.skipOptional(pack: basics, expectedIndex: index), "mandatory hands-on step cannot be bypassed")
    }
    guard let optional = basics.steps.firstIndex(where: { $0.optional == true }) else { return }
    var session = TutorialSession(pack: basics)
    session.index = optional
    check(session.skipOptional(pack: basics, expectedIndex: optional), "explicitly skip an optional item")
    let saved = try JSONDecoder().decode(TutorialSession.self, from: JSONEncoder().encode(session))
    check(saved.records?.last?.method == "skipped" && saved.completionSummary.contains("略过选做 1"), "saved progress distinguishes skipped from observed")
    var hidden = item("添加文件", "", false, "AXButton")
    hidden.rect.origin.x = 1200
    var overlay = item("添加文件", "", false, "AXButton")
    overlay.source = "画面文字"
    check(snapshot([hidden, overlay], 0).featureWindow().items.isEmpty, "feature steps ignore offscreen or OCR guesses")
}
