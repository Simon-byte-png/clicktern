import AppKit
import ApplicationServices
import Foundation

// Replay accessibility observations against the shipping course files. With --live,
// report only known UI landmarks from the already-open official WorkBuddy window.
let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
let directory = root.appendingPathComponent("CourseLab/workbuddy/explore")
let courseIDs = ["assistants", "tools", "schedules-library", "discover"]
let packs = try courseIDs.map { suffix in
    let file = directory.appendingPathComponent("workbuddy-" + suffix + ".json")
    let pack = try JSONDecoder().decode(TutorialPack.self, from: Data(contentsOf: file))
    try pack.validate()
    return pack
}

if CommandLine.arguments.contains("--live") {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.tencent.workbuddy.mac")
    guard let app = apps.first(where: { SetupState.isOfficialProcess($0.processIdentifier) }) else {
        print("Live check unavailable: no running signed WorkBuddy process.")
        exit(2)
    }
    func sample() -> Observation {
        AccessibilityReader.read(pid: app.processIdentifier, documentName: "WorkBuddy", dialogs: [], webContent: true)
    }
    var actual = sample()
    // Electron can be building its accessibility tree during the first read.
    if !actual.complete && !actual.window.isEmpty { actual = sample() }
    guard !actual.window.isEmpty else {
        print("Live check unavailable: WorkBuddy has no readable main window.")
        exit(2)
    }
    guard actual.complete, !actual.items.isEmpty else {
        print("The WorkBuddy main window was found, but its accessibility scan is incomplete.")
        exit(2)
    }
    let known = ["新建任务","助理","专家·技能·连接器","定时任务","资料库","发现","更多","灵感","应用·网站",
                 "创建助理","搜索专家","搜索技能","搜索连接器","从本地上传","运行记录","新建应用","打开网页预览 →"]
    let items = actual.featureWindow()
    let landmarks = known.filter { TutorialSelector(names: [$0]).find(in: items, run: "") != nil }
    print("Live window readable. Visible known landmarks: " + landmarks.joined(separator: ", "))
    for pack in packs {
        let session = TutorialSession(pack: pack)
        let first = pack.steps[0]
        let targetFound = first.target?.find(in: items, run: session.run) != nil
        print("\(pack.id): entry target=\(targetFound), first step ready=\(session.ready(actual, pack: pack))")
    }
    exit(0)
}

var checks = 0
func require(_ result: Bool, _ message: String) {
    checks += 1
    guard result else { fatalError(message) }
}
func item(_ label: String, role: String = "AXStaticText", value: String = "", hint: String? = nil,
          classes: [String]? = nil) -> UIItem {
    UIItem(id: UUID().uuidString, role: role, title: label, detail: "", value: value,
           rect: CGRect(x: 25, y: 30, width: 100, height: 24), enabled: true, selected: false,
           source: "fixture", placeholder: hint, domClasses: classes)
}
func editor(_ hint: String, _ value: String) -> UIItem {
    item("", role: "AXTextField", value: value, hint: hint)
}
var tick = 0
func screen(_ items: UIItem...) -> Observation {
    tick += 1
    return Observation(items: items, window: CGRect(x: 0, y: 0, width: 900, height: 600),
                       title: "WorkBuddy", complete: true, timestamp: Date(timeIntervalSince1970: Double(tick)))
}
func state(_ pack: TutorialPack, _ title: String) -> TutorialSession {
    var session = TutorialSession(pack: pack)
    guard let index = pack.steps.firstIndex(where: { $0.title == title }) else { fatalError("Missing step " + title) }
    session.index = index
    return session
}

let assistant = packs[0]
for destination in ["暂无助理。", "查看档案", "微信小程序", "钉钉机器人集成"] {
    var session = TutorialSession(pack: assistant)
    require(!session.advance(screen(item("助理"), item("本地助理")), pack: assistant, confirmed: true), "Sidebar alone passed assistant review")
    let panel = screen(item(destination))
    require(!session.advance(panel, pack: assistant), "Assistant scope review skipped learner confirmation")
    require(session.advance(panel, pack: assistant, confirmed: true), "Couldn't review assistant entry")
    let settings = screen(item("钉钉机器人集成"), item("自动截断上下文时间"))
    require(session.advance(settings, pack: assistant, confirmed: true), "Couldn't open assistant settings")
    require(session.advance(settings, pack: assistant, confirmed: true), "Couldn't review remote channels")
    require(session.skipOptional(pack: assistant, expectedIndex: session.index), "Memory control step must be skippable")
    require(session.complete, "Assistant course should complete after 4 steps")
}
// Verify normal-window targets dock completely outside the right edge of WorkBuddy (zero overlap)
let docRect = CGRect(x: 100, y: 100, width: 1000, height: 700)
let leftTarget = CGRect(x: 140, y: 420, width: 80, height: 32)
let placed = BubbleLayout.docked(document: docRect, target: leftTarget, screen: CGRect(x: 0, y: 0, width: 1440, height: 900), size: CGSize(width: 276, height: 180))
require(placed.mode == .outsideRight && !placed.frame.intersects(docRect) && placed.frame.minX >= docRect.maxX,
        "Panel failed to dock outside right edge with zero overlap")

let market = packs[1]
for (title, placeholder) in [("搜索专家","搜索专家职称或描述"), ("搜索技能","搜索技能"), ("搜索连接器","搜索连接器")] {
    var session = state(market, title)
    require(!session.advance(screen(editor("搜索聊天记录","设计")), pack: market), "Wrong search field matched " + title)
    require(!session.advance(screen(editor(placeholder, placeholder)), pack: market), "Placeholder counted as a search")
    require(session.advance(screen(editor(placeholder,"任意用户选择的词")), pack: market), "Couldn't search own keyword " + title)
}

let schedule = packs[2]
var upload = state(schedule, "从本地上传练习资料")
require(!upload.advance(screen(item("从本地上传")), pack: schedule, confirmed: true), "Open file action counted as upload")
let uploaded = screen(item("已成功上传 练习记录.txt 到我的资料库"))
require(upload.advance(uploaded, pack: schedule, confirmed: true), "Upload success notice not matched")
var retrieval = state(schedule, "找回一份资料")
require(retrieval.advance(screen(editor("搜索文件","练习记录")), pack: schedule, confirmed: true), "Existing records must be reusable")
var enable = state(schedule, "让计划生效")
require(!enable.advance(screen(item("新建定时任务"),editor("输入任务名称","我的周报"),item("确定")), pack: schedule, confirmed: true), "Editing form counted as enabled schedule")
require(enable.advance(screen(item("运行记录"),item("下一次运行 明早 9:00")), pack: schedule, confirmed: true), "Saved enabled schedule review failed")

let discovery = packs[3]
var creation = state(discovery, "进入应用创作")
var evidence = FeatureStepEvidence()
func canCreate(_ observation: Observation) -> Bool {
    evidence.observe(observation, session: creation, pack: discovery)
    return creation.ready(observation, pack: discovery, evidence: evidence)
}
require(!canCreate(screen(item("新建应用"))), "Application catalog counted as app creation")
require(!canCreate(screen(editor("", ""),item("发送"),item("WorkBuddy，我帮你"))), "Ordinary chat counted as app creation")
let appDraft = screen(editor("", "创建一个...的应用"),item("发布为应用"))
require(canCreate(appDraft), "Creation chip or injected template was not recognized")
require(creation.advance(appDraft, pack: discovery, confirmed: true, evidence: evidence), "Failed to confirm app composer")

var preview = state(discovery, "在预览里试一次")
var interaction = FeatureStepEvidence()
func canReview(_ observation: Observation) -> Bool {
    interaction.observe(observation, session: preview, pack: discovery)
    return preview.ready(observation, pack: discovery, evidence: interaction)
}
let previewPanel = item("", role: "AXGroup", classes: ["detail-main__preview-slot--browser", "detail-main__preview-slot--active"])
let unchecked = item("标为完成", role: "AXCheckBox", value: "0")
let checked = item("标为完成", role: "AXCheckBox", value: "1")
require(!canReview(screen(item("做同款"),previewPanel,unchecked)), "Gallery case armed the app interaction")
require(!canReview(screen(previewPanel,checked)), "An already checked item counted as a new interaction")
require(!canReview(screen(previewPanel,unchecked)), "An unchanged checkbox counted as a click")
require(!canReview(screen(previewPanel,unchecked)), "Waiting counted as a click")
let action = screen(previewPanel,checked)
require(canReview(action), "Real checkbox change not recognized")
require(!preview.advance(action, pack: discovery, evidence: interaction), "Click alone proved count changed")
require(preview.advance(action, pack: discovery, confirmed: true, evidence: interaction), "User-reviewed preview failed to finish")
var noApps = state(discovery, "找到自己的应用页")
while noApps.index < discovery.steps.count {
    require(noApps.skipOptional(pack: discovery, expectedIndex: noApps.index), "App creation must be skippable")
}
require(noApps.records?.allSatisfy { $0.method == "skipped" } == true, "Skipped app activity was recorded as built")
print("Passed \(checks) feature flow checks against four lesson files.")
