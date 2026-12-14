import Foundation

let window = CGRect(x: 0, y: 0, width: 900, height: 500)
let pane = CGRect(x: 200, y: 0, width: 700, height: 500)
func item(_ role: String, _ title: String = "", value: String = "", x: CGFloat = 300, enabled: Bool = true) -> UIItem {
    UIItem(id: UUID().uuidString, role: role, title: title, detail: "", value: value,
           rect: CGRect(x: x, y: 50, width: 18, height: 10), enabled: enabled, selected: false, source: "test")
}
var failures = 0
func check(_ name: String, _ expected: WorkBuddyInterface, _ items: [UIItem],
           title: String = "WorkBuddy", complete: Bool = true, area: CGRect = window,
           scoped: CGRect? = pane, bound: Bool = false) {
    let o = Observation(items: items, window: area, title: title, complete: complete, contentRegion: scoped)
    let actual = WorkBuddyInterface.inspect(o, windowTitle: "WorkBuddy", hasExerciseMessage: bound)
    if actual == expected { print("PASS " + name) }
    else { print("FAIL \(name): expected \(expected), got \(actual)"); failures += 1 }
}

let editor = item("AXTextArea", value: "an existing draft")
let send = item("AXButton", "发送", enabled: false)
let newTask = item("AXRadioButton", "新建任务", x: 40)
check("moved controls and a preexisting draft still identify chat", .recognized, [editor, send])
check("empty editor and disabled send still identify chat", .recognized, [item("AXTextArea"), send])
check("interface evidence from a partial scan is withheld", .incomplete, [editor, send], complete: false)
check("wrong window cannot contribute any evidence", .noWindow, [editor, send], title: "设置")
check("a minimized/hidden window cannot contribute evidence", .noWindow, [editor, send], area: .zero)
check("settings search box plus sidebar new task is insufficient", .noChatControls, [newTask, item("AXTextField", "搜索设置")])
check("sidebar buttons alone cannot look like a chat", .noComposer, [newTask, send, item("AXTextField", "搜索历史", x: 30)])
check("a missing send control cannot be substituted by similarly worded message text", .noChatControls,
      [editor, item("AXStaticText", "发送消息")])
check("first task with send hidden until editing is recognized from home landmark", .recognized,
      [newTask, editor, item("AXHeading", "WorkBuddy，我帮你")])
check("bound conversation is recognized while send is replaced during generation", .recognized, [editor], bound: true)
check("two active editors require disambiguation", .ambiguousComposer, [editor, item("AXTextField", "搜索"), send])
check("send and editor from an unscoped window cannot open the course", .noChatArea, [editor, send], scoped: nil)
check("sidebar marker from an unscoped pane cannot establish a conversation", .noChatArea, [newTask, editor], scoped: nil, bound: true)
print("\(failures) failures")
exit(failures == 0 ? 0 : 1)
