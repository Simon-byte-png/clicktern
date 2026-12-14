import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let file = root.appendingPathComponent("CourseLab/workbuddy/explore/workbuddy-basics.json")
let pack = try JSONDecoder().decode(TutorialPack.self, from: Data(contentsOf: file))
try pack.validate()

var checkCount = 0

func check(_ result: Bool, _ label: String) {
    guard result else {
        print("FAIL: \(label)")
        exit(1)
    }
    checkCount += 1
}

func item(_ role: String, _ name: String = "", value: String = "", classes: [String] = []) -> UIItem {
    UIItem(id: UUID().uuidString, role: role, title: name, detail: "", value: value,
           rect: CGRect(x: 120, y: 120, width: 90, height: 20), enabled: true,
           selected: false, source: "辅助功能", domClasses: classes)
}

func editor(_ value: String) -> UIItem {
    item("AXTextArea", value: value)
}

func workspace(_ name: String) -> UIItem {
    item("AXPopUpButton", name, classes: ["cr-workspace-picker"])
}

func frame(_ items: [UIItem], at offset: Int, folderPanel: Bool = false) -> Observation {
    var result = Observation()
    result.window = CGRect(x: 0, y: 0, width: 1000, height: 700)
    result.items = items
    result.title = "WorkBuddy"
    result.complete = true
    result.timestamp = Date(timeIntervalSinceReferenceDate: Double(offset))
    result.folderPanelOpen = folderPanel
    return result
}

func ready(step: Int, frames: [Observation]) -> Bool {
    var session = TutorialSession(pack: pack)
    session.index = step
    var evidence = FeatureStepEvidence()
    for observation in frames {
        evidence.observe(observation, session: session, pack: pack)
    }
    return session.ready(frames.last!, pack: pack, evidence: evidence)
}

let list = item("AXList", classes: ["cr-trigger-search-panel__scroll"])
let contextPanel = item("AXGroup", classes: ["cr-trigger-search-panel", "cr-trigger-search-panel--compact"])
let choose = workspace("选择分组")
let group = workspace("课堂练习")
let folder = workspace("材料")
let menu = [item("AXMenuItem", "新建分组"), item("AXMenuItem", "选择本地文件夹")]
let blank = frame([editor("")], at: 0)

// On WorkBuddy 5.12.3 the empty editor can expose the hint as its value,
// with zero-width characters, and have no AXPlaceholderValue at all.
let hint = "\u{FEFF}今天帮你做些什么？@ 添加上下文，/调用技能与指令"
check(ready(step: 0, frames: [frame([editor(hint), choose], at: 0)]), "actual empty-editor hint is accepted")
check(!ready(step: 0, frames: [frame([editor("我的草稿"), choose], at: 0)]), "existing draft is preserved")

check(!ready(step: 3, frames: [blank, frame([editor("@")], at: 1)]), "typing @ alone cannot advance")
check(ready(step: 3, frames: [blank, frame([editor("@"), list, contextPanel], at: 1)]), "visible @ menu passes")
check(!ready(step: 4, frames: [blank, frame([editor("/"), list, contextPanel], at: 1)]), "an old @ menu cannot satisfy /")
check(!ready(step: 4, frames: [blank, frame([editor("/")], at: 1)]), "typing / alone cannot advance")
check(!ready(step: 4, frames: [blank, frame([editor(""), item("AXButton", "技能")], at: 1)]), "sidebar skills entry cannot satisfy /")
check(ready(step: 4, frames: [blank, frame([editor("/"), list], at: 1)]), "visible / menu passes")

let plus = item("AXPopUpButton", classes: ["cr-add-menu__trigger"])
let addFiles = item("AXStaticText", "添加文件")
check(!ready(step: 6, frames: [frame([plus], at: 0)]), "the closed plus button cannot prove the menu was seen")
check(ready(step: 6, frames: [frame([addFiles], at: 0), frame([addFiles], at: 1)]), "the attachment entry suffices without opening a file picker")

var groupName = item("AXTextField", value: "课堂练习")
groupName.placeholder = "输入分组名称"
let chooseGroup = [frame([choose], at: 0), frame([choose] + menu, at: 1)]
check(!ready(step: 1, frames: chooseGroup + [frame([group], at: 2)]), "picking a recent group is not creating a new one")
check(ready(step: 1, frames: chooseGroup + [frame([choose, groupName], at: 2), frame([group], at: 3)]), "the created group is active")

let chooseFolder = [frame([group], at: 0), frame([group] + menu, at: 1)]
let openFolderPanel = frame([group], at: 2, folderPanel: true)
check(!ready(step: 2, frames: chooseFolder + [frame([folder], at: 2)]), "a recent item is not a native local-folder selection")
check(!ready(step: 2, frames: chooseFolder + [openFolderPanel, frame([group], at: 3)]), "cancelling does not complete the exercise")
check(ready(step: 2, frames: chooseFolder + [openFolderPanel, frame([folder], at: 3)]), "the chosen folder is active")
check(pack.steps[1...4].allSatisfy { $0.requiresObservation == true && $0.optional != true }, "all four practical tasks require evidence")
check(pack.steps[6].confirmation != nil && pack.steps[6].practiceAction == nil, "attachment acknowledgement requires no upload")
// WorkBuddy 5.13.1 regressions: selected /goal pill without open search panel, and Ask-only mode popover.
check(ready(step: 5, frames: [frame([editor(""), item("AXButton", "目标模式")], at: 0)]), "selected /goal pill satisfies goal mode step")
let modeRow = item("AXStaticText", "模式")
let askSwitch = item("AXStaticText", "仅问答 Ask")
check(ready(step: 7, frames: [frame([modeRow], at: 0), frame([modeRow, askSwitch], at: 1)]), "WorkBuddy 5.13.1 Ask-only mode menu passes")
print("PASS: \(checkCount) first-course checks")
