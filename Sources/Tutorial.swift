import Foundation

// A course is data: selectors, observable conditions, copyable examples and
// explicit learner acknowledgements. It cannot run scripts or click controls.
struct TutorialSelector: Codable {
    enum Control: String, Codable { case newTask, send, composer, workspacePicker }
    var control: Control? = nil
    var roles: [String]? = nil
    var names: [String]? = nil
    var values: [String]? = nil
    var contains: [String]? = nil
    var excludes: [String]? = nil
    var enabled: Bool? = nil
    var maxLength: Int? = nil
    var last: Bool? = nil
    var anyOf: [TutorialSelector]? = nil
    var identifiers: [String]? = nil
    var domClasses: [String]? = nil
    var placeholders: [String]? = nil
    var selected: Bool? = nil
    var valueNonempty: Bool? = nil

    static func normalized(_ text: String) -> String {
        text.filter { !$0.isWhitespace && $0 != "\u{FEFF}" && $0 != "\u{200B}" }
    }
    func matches(_ item: UIItem, run: String) -> Bool {
        func expand(_ s: String) -> String { Self.normalized(s.replacingOccurrences(of:"{{run}}",with:run)) }
        let fields=[item.title,item.detail,item.value].map(Self.normalized)
        let content=fields.joined(separator:"|")
        switch control {
        case .newTask: guard WorkBuddyControls.isNewTask(item) else { return false }
        case .send: guard WorkBuddyControls.isSend(item) else { return false }
        case .composer: guard WorkBuddyControls.isComposer(item) else { return false }
        case .workspacePicker: guard item.isWorkspacePicker else { return false }
        case nil: break
        }
        if let roles, !roles.contains(item.role) { return false }
        let label = Self.normalized(item.detail.components(separatedBy:" · ").first ?? "")
        if let names, !names.contains(where:{fields.contains(expand($0)) || label == expand($0)}) { return false }
        if let anyOf, !anyOf.contains(where:{ $0.matches(item,run:run) }) { return false }
        if let identifiers, !identifiers.contains(item.identifier) { return false }
        if let domClasses, !domClasses.contains(where:{ item.domClasses?.contains($0) == true }) { return false }
        if let placeholders, !placeholders.contains(where: { expand($0) == Self.normalized(item.placeholder ?? "") }) { return false }
        if let selected, item.selected != selected { return false }
        if let valueNonempty {
            let text = Self.normalized(item.value)
            if (!text.isEmpty && text != Self.normalized(item.placeholder ?? "")) != valueNonempty { return false }
        }
        if let values, !values.contains(where:{ Self.normalized(item.value) == expand($0) }) { return false }
        if let contains, !contains.allSatisfy({content.contains(expand($0))}) { return false }
        if let excludes, excludes.contains(where:{content.contains(expand($0))}) { return false }
        if let enabled, item.enabled != enabled { return false }
        // Use the longest actual field, not the duplicated title/detail/value.
        if let maxLength, (fields.map(\.count).max() ?? 0) > maxLength { return false }
        return true
    }
    func find(in o: Observation, run: String) -> UIItem? {
        let matches=o.items.filter { self.matches($0,run:run) }
        if control != nil { return matches.count == 1 ? matches[0] : nil }
        return last == true ? matches.last:matches.first
    }
}

struct TutorialCondition: Codable {
    enum Kind: String, Codable { case exists, absent, newTaskPage, emptyComposer }
    var kind: Kind
    var selector: TutorialSelector
    func satisfied(in o: Observation, run: String, wholeWindow: Bool = false) -> Bool {
        let pane = wholeWindow ? o.featureWindow() : o.tutorialContent()
        switch kind {
        case .newTaskPage:
            let navigation = o.items.filter(WorkBuddyControls.isNewTask)
            if navigation.count == 1 && (navigation[0].selected || navigation[0].value == "1") { return true }
            return selector.find(in:pane,run:run) != nil
        case .emptyComposer:
            guard let editor = WorkBuddyControls.onlyComposer(in: pane) else { return false }
            if selector.matches(editor,run:run) { return true }
            guard let placeholder = editor.placeholder, !placeholder.isEmpty else { return false }
            return TutorialSelector.normalized(editor.value) == TutorialSelector.normalized(placeholder)
        case .exists: return selector.find(in:pane,run:run) != nil
        case .absent: return o.complete && !pane.items.contains { selector.matches($0,run:run) }
        }
    }
}

struct TutorialStep: Codable {
    var title: String
    var instruction: String
    var target: TutorialSelector?
    var conditions: [TutorialCondition]
    var confirmation: String?
    var example: String?
    var alternative: String
    var waiting: String
    var action: String? = nil
    var resultExample: String? = nil
    var after: [TutorialCondition]? = nil
    var requiresObservation: Bool? = nil
    var optional: Bool? = nil
    var practiceAction: WorkspacePracticeAction? = nil

    var targetsSendButton: Bool {
        target?.control == .send || (target?.names?.contains("发送") == true && target?.roles?.contains("AXButton") == true)
    }
}

struct TutorialCompletion: Codable {
    var title: String
    var instruction: String
    var evidence: String
}

struct TutorialPack: Codable {
    var schemaVersion: Int
    var revision: Int
    var id: String
    var title: String
    var summary: String
    var bundleID: String
    var appPath: String
    var windowTitle: String
    var testedVersion: String
    var conversationFromStep: Int
    var conversationMarker: TutorialSelector
    var steps: [TutorialStep]
    var completion: TutorialCompletion? = nil
    var exploresInterface: Bool { schemaVersion == 2 }

    func material(at index: Int) -> String? {
        guard steps.indices.contains(index) else { return nil }
        let step = steps[index]
        if let example = step.example { return example }
        guard step.targetsSendButton || step.target?.control == .composer || step.target?.roles?.contains("AXTextArea") == true else { return nil }
        return steps[..<index].last(where: { $0.action == "copy" })?.example
    }

    func validate() throws {
        guard [1,2].contains(schemaVersion), revision > 0, !id.isEmpty,
              bundleID == "com.tencent.workbuddy.mac", appPath == "/Applications/WorkBuddy.app",
              windowTitle == "WorkBuddy", (1...30).contains(steps.count),
              (exploresInterface ? conversationFromStep == steps.count : (0..<steps.count).contains(conversationFromStep)),
              steps.allSatisfy({ step in
                  if step.requiresObservation == true && step.optional == true { return false }
                  if step.practiceAction != nil && step.requiresObservation != true { return false }
                  return exploresInterface ? step.action == nil :
                      step.practiceAction == nil && step.after == nil && step.requiresObservation == nil && step.optional == nil
              }),
              steps.allSatisfy({ !$0.title.isEmpty && (!$0.conditions.isEmpty || $0.action == "copy") && ($0.action == nil || ($0.action == "copy" && $0.example != nil)) }) else {
            throw NSError(domain:"Tutorial",code:1,userInfo:[NSLocalizedDescriptionKey:"课程格式或应用范围不受支持。"])
        }
    }
    var definition: LessonDefinition {
        .init(id:id,title:title,summary:summary,bundleID:bundleID,appPath:appPath,
              resource:id,fileExtension:"json",total:steps.count+1,dialogs:[],tutorial:self)
    }
}

enum TutorialLibrary {
    static var directory: URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("LibreOfficeCoach/Courses",isDirectory:true)
    }
    static var verifiedDirectory: URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("LibreOfficeCoach/VerifiedCourses",isDirectory:true)
    }
    static func load(
        bundledDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("Courses"),
        verifiedDirectory: URL? = verifiedDirectory,
        localDirectory: URL? = directory,
        allowLocal: Bool = (Bundle.main.object(forInfoDictionaryKey:"CoachAllowLocalCourses") as? Bool ?? true)
    ) -> [TutorialPack] {
        var result=[String:TutorialPack]()
        // Verified updates override bundled copies without changing the signed app binary;
        // local course files are additionally loaded when enabled in development builds.
        var directories=[URL]()
        if let bundledDirectory { directories.append(bundledDirectory) }
        if let verifiedDirectory { directories.append(verifiedDirectory) }
        if allowLocal, let localDirectory { directories.append(localDirectory) }
        for directory in directories {
            for url in (try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)) ?? [] where url.pathExtension == "json" {
                if let data=try? Data(contentsOf:url),data.count<200_000,
                   let pack=try? JSONDecoder().decode(TutorialPack.self,from:data),
                   (try? pack.validate()) != nil {
                    // An old copy must not silently downgrade a newer bundled or verified lesson.
                    if pack.revision >= (result[pack.id]?.revision ?? 0) { result[pack.id]=pack }
                }
            }
        }
        return result.values.sorted{$0.id<$1.id}
    }
}

struct TutorialSession: Codable {
    struct CompletionRecord: Codable {
        var step: Int
        var method: String
        var date: Date
    }
    var lesson: String
    var revision: Int
    var run: String
    var index=0
    var acknowledgements=[Int]()
    var complete=false
    // Optional for compatibility with sessions created before completion sources existed.
    var records: [CompletionRecord]? = nil

    init(pack: TutorialPack) {
        lesson=pack.id;revision=pack.revision;run="COACH-"+String(UUID().uuidString.prefix(8))
    }
    func compatible(with pack: TutorialPack) -> Bool {
        lesson == pack.id && revision == pack.revision && (0...pack.steps.count).contains(index)
            && complete == (index == pack.steps.count) && !run.isEmpty
    }
    func bound(to o: Observation, pack: TutorialPack) -> Bool {
        o.title == pack.windowTitle && !o.items.isEmpty &&
        (pack.exploresInterface || index < pack.conversationFromStep || pack.conversationMarker.find(in:o.tutorialContent(),run:run) != nil)
    }
    func ready(_ o: Observation, pack: TutorialPack, evidence: FeatureStepEvidence = .init()) -> Bool {
        guard index < pack.steps.count, pack.steps[index].action != "copy", o.complete, bound(to:o,pack:pack) else { return false }
        if pack.exploresInterface {
            let step = pack.steps[index]
            if step.after != nil || step.practiceAction != nil { return evidence.proves(self) }
            return step.conditions.allSatisfy { $0.satisfied(in:o,run:run,wholeWindow:true) }
        }
        if pack.steps[index].target?.control == .composer, WorkBuddyControls.onlyComposer(in:o.tutorialContent()) == nil { return false }
        return pack.steps[index].conditions.allSatisfy{$0.satisfied(in:o,run:run)}
    }

    private func containsPracticeDraft(_ pane: Observation, material: String) -> Bool {
        guard let editor = WorkBuddyControls.onlyComposer(in: pane) else { return false }
        return TutorialSelector.normalized(editor.value) == TutorialSelector.normalized(expand(material))
    }

    // Only diagnose a missing control once we know what the learner is doing.
    // Waiting for a reply or returning to a different conversation is normal.
    func controlIssue(in o: Observation, pack: TutorialPack) -> String? {
        guard pack.steps.indices.contains(index), o.complete, o.contentRegion != nil, bound(to:o,pack:pack) else { return nil }
        let step = pack.steps[index]
        let pane = o.tutorialContent()
        if let home = step.conditions.first(where: { $0.kind == .newTaskPage }),
           home.satisfied(in:o,run:run), WorkBuddyControls.onlyComposer(in:pane) == nil {
            return "已找到新任务页，但还没定位到唯一的输入框。"
        }
        if step.targetsSendButton, let material = pack.material(at:index), containsPracticeDraft(pane,material:material) {
            let buttons = pane.items.filter(WorkBuddyControls.isSend)
            if buttons.isEmpty { return "已找到本轮材料，但没找到「发送」按钮。" }
            if buttons.count > 1 { return "当前有两个或更多「发送」按钮，暂时无法确定要用哪一个。" }
        }
        return nil
    }
    @discardableResult mutating func advance(_ o: Observation, pack: TutorialPack, confirmed: Bool=false, evidence: FeatureStepEvidence = .init()) -> Bool {
        guard ready(o,pack:pack,evidence:evidence),pack.steps[index].confirmation == nil || confirmed else{return false}
        finishStep(pack:pack,method:confirmed ? "reviewed":"observed")
        return true
    }
    private mutating func finishStep(pack:TutorialPack,method:String) {
        if method == "reviewed" || method == "manual" { acknowledgements.append(index+1) }
        if records == nil { records=[] }
        records?.append(.init(step:index+1,method:method,date:Date()))
        index += 1;complete=index == pack.steps.count
    }
    @discardableResult mutating func copied(pack:TutorialPack) -> Bool {
        guard !complete,index<pack.steps.count,pack.steps[index].action == "copy" else{return false}
        finishStep(pack:pack,method:"copied");return true
    }
    @discardableResult mutating func confirmManually(pack:TutorialPack,expectedIndex:Int) -> Bool {
        // Deliberately independent of the reader: this is the escape hatch when it fails.
        guard compatible(with:pack),!complete,index==expectedIndex,index<pack.steps.count,
              pack.steps[index].requiresObservation != true else{return false}
        finishStep(pack:pack,method:"manual");return true
    }
    /// Unconditional escape hatch: lets the learner skip or continue after a 5-second timeout without deadlocking.
    @discardableResult mutating func forceAdvance(pack:TutorialPack,expectedIndex:Int,method:String="skipped") -> Bool {
        guard compatible(with:pack),!complete,index==expectedIndex,index<pack.steps.count else{return false}
        finishStep(pack:pack,method:method);return true
    }
    @discardableResult mutating func skipOptional(pack: TutorialPack, expectedIndex: Int) -> Bool {
        guard compatible(with:pack), !complete, index == expectedIndex, pack.steps[index].optional == true else { return false }
        finishStep(pack:pack,method:"skipped")
        return true
    }
    var completionSummary:String {
        guard let records else{return "这是旧版进度，未记录每步的识别方式。"}
        let automatic=records.filter{$0.method=="observed"}.count
        let reviews=records.filter{$0.method=="reviewed"}.count
        let manual=records.filter{$0.method=="manual"}.count
        let copied=records.filter{$0.method=="copied"}.count
        let skipped=records.filter{$0.method=="skipped"}.count
        if copied == 0 {
            return "界面识别 \(automatic) 步 · 亲自核对 \(reviews) 步 · 手动继续 \(manual) 步" +
                (skipped > 0 ? " · 略过选做 \(skipped) 步。" : "。") +
                (manual > 0 ? "手动继续的步骤未经自动验证。" : "")
        }
        return "自动识别 \(automatic) 步 · 复制材料 \(copied) 步 · 核对结果 \(reviews) 步 · 手动继续 \(manual) 步。手动继续的步骤未经自动验证。"
    }
    func expand(_ text: String) -> String {text.replacingOccurrences(of:"{{run}}",with:run)}
    func guidance(_ o: Observation, pack: TutorialPack, preview: Int?=nil, alternate: Bool=false, evidence stepEvidence: FeatureStepEvidence = .init()) -> Guidance {
        let at=preview ?? index
        if at >= pack.steps.count {
            let completion=pack.completion ?? TutorialCompletion(
                title:"本次练习步骤已完成",instruction:"可以回看步骤，再用一份新材料独立试一次。",
                evidence:"已通过这门课的界面检查和必要的人工确认；不等于已经独立掌握。")
            if preview != nil {
                return .init(number:pack.steps.count+1,title:"完成页预览",instruction:"返回实操后，仍从原来未完成的步骤继续。",why:"",target:nil,evidence:"仅预览，实际进度没有改变，也不算完成。")
            }
            return .init(number:pack.steps.count+1,title:completion.title,instruction:completion.instruction,why:"",target:nil,evidence:completionSummary)
        }
        let step=pack.steps[at]
        let isBound=bound(to:o,pack:pack)
        let evidence: String
        if preview != nil {
            evidence = "仅预览，实际进度没有改变。"
        } else if o.title != pack.windowTitle {
            evidence = "打开 WorkBuddy，回到练习窗口。"
        } else if !o.complete {
            evidence = "当前界面尚未读全，保留这一步，稍后重新检查。"
        } else if !isBound && index >= pack.conversationFromStep {
            evidence = "在 WorkBuddy 打开原来的任务，找到含 \(run) 的练习消息。本步进度已保存。"
        } else if ready(o,pack:pack,evidence:stepEvidence) && step.confirmation != nil {
            evidence = "已找到对应画面，请核对上面的结果后确认。"
        } else {
            evidence = expand(step.waiting)
        }
        var instruction = expand(alternate ? step.alternative:step.instruction)
        let pane = o.tutorialContent()
        let navigationTarget = step.target?.control == .newTask || (at == 0 && step.target?.names?.contains("新建任务") == true)
        let targetRegion = pack.exploresInterface ? o.featureWindow() : (navigationTarget ? o : pane)
        var target = preview == nil && isBound && o.complete ? step.target?.find(in:targetRegion,run:run) : nil
        if at == 0, preview == nil, !alternate, isBound, o.complete,
           let blank = step.conditions.first(where: { $0.kind == .emptyComposer }),
           WorkBuddyControls.onlyComposer(in:pane) != nil, !blank.satisfied(in:o,run:run) {
            instruction = "输入框里还有内容。先保留草稿，再打开一个空白任务。"
        }
        if preview == nil, step.targetsSendButton, let material = pack.material(at: at) {
            target = nil
            if !o.complete || !isBound {
                instruction = "回到这次练习的 WorkBuddy 对话，等气泡找到输入框。"
            } else if ready(o,pack:pack) {
                instruction = "练习消息已发出，等 WorkBuddy 回复。"
            } else if containsPracticeDraft(pane,material:material) {
                target = step.target?.find(in:pane,run:run)
                if target == nil { instruction = "等 WorkBuddy 的「发送」按钮可用，再发送这份材料。" }
            } else {
                instruction = "输入框里没有本轮的完整材料。先保留草稿，再从「遇到问题」重新复制练习材料。"
            }
        }
        return .init(number:at+1,title:step.title,
                     instruction:instruction,why:"",
                     target:target,
                     evidence:evidence)
    }
}

struct TutorialBookmarks {
    let defaults: UserDefaults

    enum Progress {
        case none
        case unavailable
        case saved(URL, TutorialSession)
    }

    // Before per-course bookmarks, these two preferences pointed to the last exercise.
    func migrateLastExercise() {
        guard let lesson = defaults.string(forKey: "lesson"),
              let path = defaults.string(forKey: "exercise"),
              defaults.string(forKey: "latestExercise." + lesson) == nil else { return }
        defaults.set(path, forKey: "latestExercise." + lesson)
    }

    func remember(_ url: URL, for lesson: String) {
        defaults.set(url.path, forKey: "latestExercise." + lesson)
        defaults.set(url.path, forKey: "exercise")
        defaults.set(lesson, forKey: "lesson")
    }

    func progress(for pack: TutorialPack) -> Progress {
        guard let path = defaults.string(forKey: "latestExercise." + pack.id) else { return .none }
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url),
              let session = try? JSONDecoder().decode(TutorialSession.self, from: data),
              session.compatible(with: pack) else { return .unavailable }
        return .saved(url, session)
    }
}

// Never advance twice from the same scan, or while the next instruction is still appearing.
struct TutorialPacer {
    var enteredAt=Date()
    var lastSample=Date.distantPast
    var readySample:Date?
    mutating func reset(now:Date=Date()) {enteredAt=now;lastSample = .distantPast;readySample=nil}
    mutating func accepts(_ o:Observation,ready:Bool,now:Date=Date())->Bool {
        guard o.timestamp>lastSample else{return false}
        lastSample=o.timestamp
        guard ready,o.complete,o.timestamp>=enteredAt,now.timeIntervalSince(o.timestamp)<3,
              now.timeIntervalSince(enteredAt)>=1.5 else{readySample=nil;return false}
        if let previous=readySample,o.timestamp>previous {return true}
        readySample=o.timestamp;return false
    }
}
