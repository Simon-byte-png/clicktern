import AppKit
import SwiftUI
import ApplicationServices

final class CoachModel: ObservableObject {
    static let firstWorkBuddyLesson = ProductInfo.firstCourseID
    static func loadHomeCourses() -> [LessonDefinition] {
        let courses = LessonCatalog.lessons.filter { $0.tutorial != nil }
        let orderedIDs = ProductInfo.current.homeCourseIDs(available: courses.map(\.id))
        var result = orderedIDs.compactMap { id in courses.first { $0.id == id } }
        if ProductInfo.current.channel == "pilot" {
            let known = Set(result.map(\.id))
            let verifiedFiles = (try? FileManager.default.contentsOfDirectory(at: TutorialLibrary.verifiedDirectory, includingPropertiesForKeys: nil)) ?? []
            let verifiedIDs = Set(verifiedFiles.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent })
            let extra = courses.filter { verifiedIDs.contains($0.id) && !known.contains($0.id) }.sorted { $0.id < $1.id }
            result.append(contentsOf: extra)
        }
        return result
    }
    @Published var homeCourses: [LessonDefinition] = CoachModel.loadHomeCourses()
    @Published var checkingCourseUpdates = false
    @Published var courseUpdateMessage: String?
    @Published var setup=SetupState.inspect()
    @Published var setupFeedback: String?
    @Published var tutorialInterface = WorkBuddyInterface.checking
    private var observedWorkBuddyProcess: WorkBuddyProcess?
    var lastSetupCheck = Date()
    @Published var started=false
    @Published var selectedLesson=firstWorkBuddyLesson
    @Published var activeLesson=firstWorkBuddyLesson
    @Published var showingHome=true
    @Published var collapsed=false
    @Published var showExample=false
    @Published var showHelp=false
    @Published var manualIndex:Int?
    @Published var diagnosticStatus="尚未开始读取。"
    @Published var stepStartedAt = Date()
    @Published var stepTimedOut = false
    @Published var hovering = false
    @Published var isDockedOutside = true
    @Published var dockMode: DockPlacementMode = .outsideRight
    @Published var userDraggedPanel = false
    static let stepUnlockDelay: TimeInterval = 5
    var pacer=TutorialPacer()
    var onHoverChanged: ((Bool) -> Void)?
    var onRedockRequested: (() -> Void)?
    let isAgentTestMode = CommandLine.arguments.contains("--agent-test-mode")
    let agentTestLessonID = CoachModel.cliFlagValue("--lesson")
    let agentStateOutputURL: URL? = CoachModel.cliFlagValue("--state-out").map { URL(fileURLWithPath: $0) }
    let agentTestObservationURL: URL? = CoachModel.cliFlagValue("--test-observation").map { URL(fileURLWithPath: $0) }
    private static func cliFlagValue(_ flag: String) -> String? {
        guard CommandLine.arguments.contains("--agent-test-mode"),
              let idx = CommandLine.arguments.firstIndex(of: flag),
              idx + 1 < CommandLine.arguments.count else { return nil }
        return CommandLine.arguments[idx + 1]
    }
    private var featureEvidence = FeatureStepEvidence()
    @Published var trusted=AXIsProcessTrusted()
    private var checkingPermissionWindow = false
    private let pendingWindowCheck = "verifyWorkBuddyWindowOnGrant"
    @Published var paused=false
    @Published var map=false
    @Published var reading=false
    @Published var status="只读取当前所选练习窗口；不上传画面。"
    @Published var guidance=Guidance(number:1,title:"在真实软件里，一步步学",instruction:"选一门课开始练习，绿框会标出下一步要点的位置。",why:"你来操作，侧栏负责提示和核对进度。",target:nil,evidence:"")
    @Published var count=0
    @Published var result=""
    @Published var ocrCount=0
    @Published var alternative=false
    @Published var assisting=false
    @Published var rescueMessage=""
    @Published var stalled=false
    @Published var previewStep:Int?
    @Published var history=PracticeHistory()
    @Published var tutorialSession:TutorialSession?
    private let bookmarks = TutorialBookmarks(defaults: .standard)
    var liveGuidance=Guidance(number:1,title:"",instruction:"",why:"",target:nil,evidence:"")
    var progressKey=""
    var lastProgress=Date()
    var assistTask:Task<Void,Never>?
    var assistancePlan:AssistancePlan? {previewStep==nil && repair==nil && !saved && observationGate == .ready ? AssistancePlan.make(lesson:activeLesson,guidance:liveGuidance,observation:observation):nil}
    var historyURL:URL? {exercise?.appendingPathExtension("progress.json")}
    var observation=Observation()
    var progress=GuidanceSession()
    var checkpointURL:URL? {exercise?.appendingPathExtension("checkpoint.json")}
    var observationGate:ObservationGate {ObservationGate.inspect(observation,lesson:activeLesson)}
    var ocr:[UIItem]=[]
    var exercise:URL?
    var saved=false
    var selectionConfirmed=false
    var generation=0
    var snapshot=ProfitSnapshot()
    var textSnapshot=TextSnapshot()
    var repair:LessonCheck?
    var definition:LessonDefinition {LessonCatalog.definition(activeLesson)}
    var tutorial:TutorialPack? {definition.tutorial}
    var tutorialStep:TutorialStep? {
        guard let pack=tutorial,let session=tutorialSession,session.index<pack.steps.count else{return nil}
        return pack.steps[session.index]
    }
    var canConfirmTutorial:Bool {
        guard trusted,!paused,previewStep==nil,tutorialInterface == .recognized,let pack=tutorial,let session=tutorialSession else{return false}
        return Date().timeIntervalSince(observation.timestamp)<6 && session.ready(observation,pack:pack,evidence:featureEvidence)
    }
    var canConfirmOrProceed:Bool {
        guard trusted,!paused,previewStep==nil,!saved,tutorial != nil,tutorialSession != nil else { return false }
        return canConfirmTutorial || stepTimedOut
    }
    var displayedStep:TutorialStep? {
        guard let pack=tutorial,let session=tutorialSession else{return nil}
        let index=previewStep.map{$0-1} ?? session.index
        return pack.steps.indices.contains(index) ? pack.steps[index]:nil
    }
    var canContinueManually:Bool {started && !paused && !showingHome && previewStep == nil && tutorialSession?.complete == false && tutorialStep?.requiresObservation != true}
    var onUpdate:(()->Void)?
    var timer:Timer?
    var scanBusy=false
    let queue=DispatchQueue(label:"coach.observation",qos:.userInitiated)

    init(){
        if Bundle.main.bundleIdentifier == "dev.samuel.realitycoach.development",
           UserDefaults.standard.string(forKey: "exercise") == nil,
           let previous = UserDefaults(suiteName: "dev.samuel.realitycoach"),
           let path = previous.string(forKey: "exercise"), let lesson = previous.string(forKey: "lesson") {
            UserDefaults.standard.set(path, forKey: "exercise")
            UserDefaults.standard.set(lesson, forKey: "lesson")
        }
        // Preserve exercises when moving the prototype to its permanent app identity.
        if ProductInfo.current.channel != "pilot", UserDefaults.standard.string(forKey:"exercise")==nil,
           let old=UserDefaults(suiteName:"dev.samuel.libreofficecoach") {
            for key in ["exercise","lesson"] {if let value=old.string(forKey:key){UserDefaults.standard.set(value,forKey:key)}}
        }
        bookmarks.migrateLastExercise()
        let lastLesson = UserDefaults.standard.string(forKey: "lesson")
        if let course = homeCourses.first(where: { $0.id == lastLesson }) ?? homeCourses.first {
            selectHomeCourse(course.id)
        }
        paused=true
        timer=Timer.scheduledTimer(withTimeInterval:0.65,repeats:true){[weak self] _ in self?.tick()} }

    func reloadCourses() {
        LessonCatalog.reload()
        homeCourses = Self.loadHomeCourses()
        let current = homeCourses.first(where: { $0.id == selectedLesson })?.id ?? homeCourses.first?.id
        if let current { selectHomeCourse(current) }
        onUpdate?()
    }
    func selectHomeCourse(_ id: String) {
        guard let pack = homeCourses.first(where: { $0.id == id })?.tutorial else { return }
        selectedLesson = id
        setupFeedback = nil
        paused = true
        switch bookmarks.progress(for: pack) {
        case .saved(let url, let session):
            setTutorial(session, at: url, pack: pack)
            status = ""
        case .none:
            setTutorial(nil, at: nil, pack: pack)
            status = ""
        case .unavailable:
            setTutorial(nil, at: nil, pack: pack)
            status = "上次的练习进度无法读取，或课程已更新。可以新开一份练习。"
        }
    }

    private func setTutorial(_ session: TutorialSession?, at url: URL?, pack: TutorialPack) {
        generation += 1
        activeLesson = pack.id
        exercise = url
        tutorialSession = session
        started = session != nil
        saved = session?.complete == true
        observation = Observation()
        featureEvidence = .init()
        tutorialInterface = .checking
        observedWorkBuddyProcess = nil
        diagnosticStatus = "等待核对任务窗口。"
        count = 0
        manualIndex = nil
        previewStep = nil
        showExample = false
        showHelp = false
        alternative = false
        rescueMessage = ""
        result = ""
        history = PracticeHistory()
        repair = nil
        progress = GuidanceSession()
        map = false
        ocr = []
        pacer.reset()
        resetStepTimer()
        if let session {
            guidance = session.guidance(observation, pack: pack)
            liveGuidance = guidance
        }
    }

    func resetStepTimer() {
        stepStartedAt = Date()
        stepTimedOut = false
    }

    func continueLesson() {
        inspectSetup()
        guard setup.canStart, trusted else { return }
        selectHomeCourse(selectedLesson)
        guard let session = tutorialSession, let exercise, let pack = tutorial else { return }
        bookmarks.remember(exercise, for: pack.id)
        showingHome = false
        paused = false
        collapsed = false
        userDraggedPanel = false
        resetStepTimer()
        if !session.complete && session.index >= pack.conversationFromStep {
            rescueMessage = "回到 WorkBuddy，打开含有练习编号 \(session.run) 的原对话，就能接着做。"
        }
        returnToExercise()
        onUpdate?()
    }
    func stepChanged(){pacer.reset();featureEvidence = .init();manualIndex=nil;showExample=false;alternative=false;rescueMessage="";resetStepTimer();persistTutorial()}
    func invalidateTutorialObservation(_ state: WorkBuddyInterface = .checking) {
        generation += 1
        featureEvidence = .init()
        observation = Observation()
        count = 0
        tutorialInterface = state
        diagnosticStatus = state.message ?? "已识别任务窗口。"
        guidance.target = nil
        liveGuidance.target = nil
        pacer.reset()
    }

    func locateAgain() {
        inspectSetup()
        invalidateTutorialObservation()
        rescueMessage = ""
        tick()
        onUpdate?()
    }
    func requestManual(){guard canContinueManually else{return};manualIndex=tutorialSession?.index;showExample=true;onUpdate?()}
    func continueManually(){
        guard canContinueManually,let at=manualIndex,let pack=tutorial,var session=tutorialSession,
              session.confirmManually(pack:pack,expectedIndex:at) else{return}
        tutorialSession=session;stepChanged();rescueMessage="上一步已按你的确认继续，未记为自动识别通过。";refreshGuidance();onUpdate?()
    }
    func skipOptionalStep() {
        guard !paused,!showingHome,previewStep == nil,let pack=tutorial,var session=tutorialSession,
              session.skipOptional(pack:pack,expectedIndex:session.index) else { return }
        tutorialSession = session
        stepChanged()
        refreshGuidance()
        onUpdate?()
    }
    func permission(){
        guard !setup.needsInstallation else{status=setup.message;return}
        UserDefaults.standard.set(true, forKey: pendingWindowCheck)
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        trusted=AXIsProcessTrustedWithOptions(options)
        if !trusted { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
    }
    private func checkWindowAfterGrant() {
        guard trusted, !checkingPermissionWindow, UserDefaults.standard.bool(forKey: pendingWindowCheck) else { return }
        guard let app = setup.runningWorkBuddy else {
            status = "辅助功能已开启。打开 WorkBuddy 后会自动核对窗口位置。"
            return
        }
        checkingPermissionWindow = true
        let pid = app.processIdentifier
        queue.async {
            let target = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(target, 0.3)
            let windows = AccessibilityReader.elements(target, kAXWindowsAttribute, limit: 10)
            let window = AccessibilityReader.namedWindow(target, windows:windows, documentName:"WorkBuddy", allowMainFallback:true)
            let readable = window.map { !AccessibilityReader.bounds($0).isEmpty } ?? false
            DispatchQueue.main.async {
                self.checkingPermissionWindow = false
                guard self.trusted, self.setup.runningWorkBuddy?.processIdentifier == pid else { return }
                if readable {
                    UserDefaults.standard.removeObject(forKey: self.pendingWindowCheck)
                    self.status = "权限已生效，已读到 WorkBuddy 的窗口位置。"
                } else {
                    self.status = "辅助功能已开启，正在等待 WorkBuddy 主窗口。"
                }
            }
        }
    }
    func returnToExercise(){
        if isAgentTestMode { return }
        guard let exercise,FileManager.default.fileExists(atPath:exercise.path) else {rescueMessage="练习文件找不到了，请新开一份练习。";return}
        let config=NSWorkspace.OpenConfiguration();config.activates=true
        if tutorial != nil {
            inspectSetup()
            guard setup.canStart, let target = setup.workBuddyURL else { rescueMessage = setup.message; return }
            let token = generation
            NSWorkspace.shared.openApplication(at: target, configuration: config) { app, error in
                DispatchQueue.main.async {
                    guard token == self.generation else { return }
                    if let error { self.rescueMessage = "无法打开 WorkBuddy。\(error.localizedDescription)" }
                    else if app?.bundleURL.map(SetupState.normalized)?.path != target.path {
                        self.rescueMessage = "另一份 WorkBuddy 正在运行。请退出它，再点回到 WorkBuddy。"
                    }
                }
            }
        } else {
            NSWorkspace.shared.open([exercise], withApplicationAt: URL(fileURLWithPath: definition.appPath), configuration: config) { _,error in
                if let error { DispatchQueue.main.async { self.status=error.localizedDescription } }
            }
        }
    }
    func persistTutorial(){
        if isAgentTestMode { return }
        guard let exercise, let session = tutorialSession else { return }
        do { try JSONEncoder().encode(session).write(to: exercise, options: .atomic) }
        catch { rescueMessage = "这一步的进度没能存到本机。\(error.localizedDescription)" }
    }
    func skipCurrentStep(method: String = "skipped") {
        guard !paused, !showingHome, previewStep == nil, let pack = tutorial, var session = tutorialSession,
              session.forceAdvance(pack: pack, expectedIndex: session.index, method: method) else { return }
        tutorialSession = session
        stepChanged()
        refreshGuidance()
        onUpdate?()
    }
    func confirmTutorial(){
        guard let pack=tutorial,var session=tutorialSession else{return}
        if canConfirmTutorial && tutorialSourceIsCurrent() {
            if session.advance(observation,pack:pack,confirmed:true,evidence:featureEvidence){tutorialSession=session;stepChanged();refreshGuidance();onUpdate?()}
            return
        }
        if stepTimedOut, session.forceAdvance(pack:pack,expectedIndex:session.index,method:"manual") {
            tutorialSession=session;stepChanged();refreshGuidance();onUpdate?()
        }
    }
    func copyTutorialExample(){
        guard !paused,previewStep==nil,let pack=tutorial,var session=tutorialSession,let text=pack.material(at:session.index) else{return}
        guard trusted, tutorialInterface == .recognized, tutorialSourceIsCurrent(),
              Date().timeIntervalSince(observation.timestamp) < 6, session.bound(to: observation, pack: pack) else {
            locateAgain()
            return
        }
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(session.expand(text),forType:.string) else{rescueMessage="复制失败，请重试。";return}
        if session.copied(pack:pack) {
            tutorialSession=session;stepChanged();refreshGuidance()
        } else {
            rescueMessage="材料已重新复制。"
        }
        onUpdate?()
    }
    func start(){
        inspectSetup()
        let allowTestReplay = isAgentTestMode && agentTestObservationURL != nil
        guard allowTestReplay || (setup.canStart && trusted) else{return}
        if allowTestReplay { trusted = true }
        assistTask?.cancel()
        guard let lesson = homeCourses.first(where: { $0.id == selectedLesson }) else {
            status = "这门课的文件没能载入，请重新解压安装包。"
            return
        }
        if let pack=lesson.tutorial {
            if isAgentTestMode {
                let session = TutorialSession(pack: pack)
                setTutorial(session, at: nil, pack: pack)
                paused = false
                showingHome = false
                collapsed = false
                userDraggedPanel = false
                onUpdate?()
                return
            }
            let dir=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("LibreOfficeCoach/Exercises",isDirectory:true)
            do {
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                let session=TutorialSession(pack:pack)
                let url = dir.appendingPathComponent(session.run + ".session.json")
                try JSONEncoder().encode(session).write(to: url, options: .withoutOverwriting)
                bookmarks.remember(url, for: pack.id)
                setTutorial(session, at: url, pack: pack)
                paused = false
                showingHome = false
                collapsed = false
                userDraggedPanel = false
                returnToExercise()
                onUpdate?()
            } catch {status=error.localizedDescription}
            return
        }
        tutorialSession=nil
        guard let original=Bundle.main.url(forResource:lesson.resource,withExtension:lesson.fileExtension) else {status="缺少练习文件，请重新构建应用。";return}
        let dir=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("LibreOfficeCoach/Exercises",isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let name=lesson.resource+"_"+String(UUID().uuidString.prefix(8))+"."+lesson.fileExtension
            let destination=dir.appendingPathComponent(name)
            try FileManager.default.copyItem(at:original,to:destination)
            alternative=false;previewStep=nil;history=PracticeHistory();rescueMessage="";stalled=false;lastProgress=Date();progress=GuidanceSession();progressKey="";liveGuidance=Guidance(number:1,title:"",instruction:"",why:"",target:nil,evidence:"")
            generation += 1;activeLesson=lesson.id;exercise=destination
            UserDefaults.standard.set(destination.path,forKey:"exercise");UserDefaults.standard.set(lesson.id,forKey:"lesson")
            saved=false;selectionConfirmed=false;result="";repair=nil;snapshot=ProfitSnapshot();textSnapshot=TextSnapshot();observation=Observation();ocr=[];ocrCount=0;started=true;paused=false
            guidance=Guidance(number:1,title:"正在打开练习",instruction:"等真实窗口准备好，再开始第一步。",why:"",target:nil,evidence:lesson.summary);onUpdate?()
            let config=NSWorkspace.OpenConfiguration();config.activates=true
            NSWorkspace.shared.open([destination],withApplicationAt:URL(fileURLWithPath:lesson.appPath),configuration:config){_,error in
                if let error {DispatchQueue.main.async{self.status=error.localizedDescription}}
            }
        } catch {status=error.localizedDescription}
    }
    func refreshGuidance(allowAdvance:Bool=false){
        if let pack=tutorial,var session=tutorialSession {
            let practicing = allowAdvance && !showingHome && !paused && !showHelp && manualIndex == nil && previewStep == nil
            if practicing, pack.exploresInterface {
                featureEvidence.observe(observation,session:session,pack:pack)
            }
            if practicing,tutorialInterface == .recognized,session.index<pack.steps.count,pack.steps[session.index].confirmation==nil,
               pacer.accepts(observation,ready:session.ready(observation,pack:pack,evidence:featureEvidence)),
               session.advance(observation,pack:pack,evidence:featureEvidence){tutorialSession=session;stepChanged()}
            saved=session.complete
            guidance=session.guidance(observation,pack:pack,preview:previewStep.map{$0-1},alternate:alternative,evidence:featureEvidence)
            liveGuidance=session.guidance(observation,pack:pack,evidence:featureEvidence)
            if tutorialInterface != .recognized {
                guidance.target = nil
                liveGuidance.target = nil
            }
            return
        }
        let gate=observationGate
        guard gate == .ready else {
            guidance=previewStep.map{RecoveryGuidance.preview(lesson:activeLesson,step:$0)} ?? progress.hold(gate)
            stalled=false
            return
        }
        let candidate:Guidance
        if activeLesson == "profit" {candidate=ProfitLesson.guide(observation,saved:saved,snapshot:snapshot,repair:repair)}
        else if activeLesson == "text" {candidate=TextLesson.guide(observation,saved:saved,snapshot:textSnapshot,repair:repair)}
        else {candidate=SortingLesson.guide(observation,saved:saved,selectionConfirmed:selectionConfirmed)}
        let decision=progress.resolve(candidate,timestamp:observation.timestamp)
        guard decision.accepted else {guidance=decision.guidance;return}
        let next=decision.guidance
        if let url=checkpointURL,let data=try? JSONEncoder().encode(GuidanceCheckpoint(next)){try? data.write(to:url,options:.atomic)}
        let key="\(next.number)|\(next.title)"
        if key != progressKey && !liveGuidance.title.isEmpty && next.number>liveGuidance.number && !assisting && previewStep==nil && repair==nil {
            history.record(step:liveGuidance.number,mode:"observed",action:liveGuidance.title);persistHistory()
        }
        if key != progressKey {progressKey=key;lastProgress=Date();stalled=false;alternative=false}
        else {stalled = !saved && Date().timeIntervalSince(lastProgress)>20}
        liveGuidance=next
        if let previewStep {guidance=RecoveryGuidance.preview(lesson:activeLesson,step:previewStep)}
        else {guidance=alternative ? RecoveryGuidance.alternate(next,lesson:activeLesson,in:observation):next}
    }
    func toggleAlternative(){alternative.toggle();refreshGuidance();onUpdate?()}
    func persistHistory(){if let url=historyURL,let data=try? JSONEncoder().encode(history){try? data.write(to:url,options:.atomic)}}
    func resumePractice(){previewStep=nil;manualIndex=nil;showExample=false;pacer.reset();repair=nil;rescueMessage="已回到真实操作进度。";refreshGuidance();onUpdate?()}
    @MainActor func skip(){
        if let pack=tutorial,let session=tutorialSession {
            manualIndex=nil;showExample=false;previewStep=min((previewStep ?? session.index+1)+1,pack.steps.count+1)
            rescueMessage="仅查看后面的提示，实际进度没有跳过，也不算完成。";refreshGuidance();onUpdate?();return
        }
        if previewStep==nil,assistancePlan != nil {assist(mode:"skipped");return}
        let current=previewStep ?? liveGuidance.number
        history.record(step:current,mode:"preview",action:"跳过并预览后续说明");persistHistory()
        previewStep=min(current+1,definition.total);rescueMessage="前面还有未完成操作，先看后续说明；点“回到实操”可继续练习。"
        refreshGuidance();onUpdate?()
    }
    @MainActor func assist(mode:String="assisted"){
        guard !assisting,let plan=assistancePlan,let exercise else{return}
        let lesson=definition,step=liveGuidance.number,token=generation
        assisting=true;rescueMessage="只在本次练习中\(plan.label)，随后检查实际结果。"
        assistTask=Task { @MainActor in
            defer{assisting=false;assistTask=nil;onUpdate?()}
            do {
                try await Task.sleep(nanoseconds:500_000_000)
                let observed=try await SelectionAssistant.execute(plan,lesson:lesson,exercise:exercise)
                try Task.checkCancellation();guard token==generation else{return}
                observation=observed;count=observed.items.count
                if activeLesson=="sort"{selectionConfirmed=true}
                history.record(step:step,mode:mode,action:plan.label);persistHistory()
                rescueMessage=mode=="skipped" ? "第 \(step) 步已记为跳过；助手已\(plan.label)，可以继续下一步。":"已帮你\(plan.label)，并核对了实际结果。接下来交给你。"
                repair=nil;alternative=false;refreshGuidance()
            } catch is CancellationError {rescueMessage="已停止代操作。请看当前选区；不会把这一步记成完成。"}
            catch {rescueMessage=error.localizedDescription}
        }
    }
    var runningLessonApp: NSRunningApplication? {
        if tutorial != nil { return setup.runningWorkBuddy }
        return NSRunningApplication.runningApplications(withBundleIdentifier: definition.bundleID).first
    }
    func isPracticeFrontmost(_ app: NSRunningApplication?) -> Bool {
        if isAgentTestMode { return app != nil || agentTestObservationURL != nil }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        return pid == ProcessInfo.processInfo.processIdentifier || pid == app?.processIdentifier
    }
    private func processIdentity(_ app: NSRunningApplication) -> WorkBuddyProcess {
        WorkBuddyProcess(pid: app.processIdentifier, launched: app.launchDate)
    }

    private func tutorialSourceIsCurrent() -> Bool {
        guard AXIsProcessTrusted(), setup.canStart, setup.matchesInstalledRelease,
              let app = setup.runningWorkBuddy else { return false }
        return observedWorkBuddyProcess == processIdentity(app)
    }

    private struct AgentObservationReplay: Codable {
        var title: String
        var window: CGRect
        var items: [UIItem]
        var complete: Bool?
    }

    func tick(){
        if isAgentTestMode, let obsURL = agentTestObservationURL {
            trusted = true
            guard started, !showingHome, !paused, !assisting, let pack = tutorial else { onUpdate?(); return }
            if let data = try? Data(contentsOf: obsURL),
               let payload = try? JSONDecoder().decode(AgentObservationReplay.self, from: data) {
                var obs = Observation()
                obs.title = payload.title
                obs.activeTitle = payload.title
                obs.window = payload.window
                obs.interactionRegion = payload.window
                obs.items = payload.items
                obs.complete = payload.complete ?? true
                obs.timestamp = Date()
                obs.contentRegion = WorkBuddyControls.chatRegion(window: obs.window, items: obs.items)
                self.observation = obs
                self.count = obs.items.count
                self.tutorialInterface = pack.exploresInterface
                    ? WorkBuddyInterface.explore(obs, windowTitle: pack.windowTitle)
                    : .recognized
                self.refreshGuidance(allowAdvance: false)
                self.onUpdate?()
            }
            return
        }
        trusted=AXIsProcessTrusted()
        if Date().timeIntervalSince(lastSetupCheck) >= 6 { inspectSetup() }
        checkWindowAfterGrant()
        if tutorial != nil && (!setup.canStart || !trusted) {
            if observedWorkBuddyProcess != nil || tutorialInterface != .checking {
                observedWorkBuddyProcess = nil
                invalidateTutorialObservation()
            }
            onUpdate?()
            return
        }
        guard started,!showingHome,!paused,!assisting else {onUpdate?();return}
        if tutorial != nil, !saved, previewStep == nil, !stepTimedOut,
           Date().timeIntervalSince(stepStartedAt) >= Self.stepUnlockDelay {
            stepTimedOut = true
            onUpdate?()
        }
        let lesson=definition
        guard let app = runningLessonApp else {
            if tutorial != nil {
                if tutorialInterface != .notRunning {
                    observedWorkBuddyProcess = nil
                    invalidateTutorialObservation(.notRunning)
                }
            } else { observation = Observation() }
            refreshGuidance()
            status="请打开本次练习的应用。"
            onUpdate?()
            return
        }
        if tutorial != nil, observedWorkBuddyProcess != processIdentity(app) {
            observedWorkBuddyProcess = processIdentity(app)
            invalidateTutorialObservation()
        }
        guard trusted, !scanBusy else { return }
        let isForeground = isPracticeFrontmost(app)
        // Continue reading only the designated WorkBuddy window while the card
        // takes focus. Foreground changes suppress automatic advancement below,
        // but must not erase evidence just as the learner presses Confirm.
        if !isForeground {pacer.reset();status="进度已保留，切回 WorkBuddy 后继续。"}
        scanBusy=true
        let token=generation,url=exercise
        let scannedStep = tutorialSession?.index
        let watchingFolder = tutorialStep?.practiceAction == .selectFolder
        queue.async {
            let obs=AccessibilityReader.read(pid:app.processIdentifier,documentName:lesson.tutorial?.windowTitle ?? url?.lastPathComponent ?? "",dialogs:lesson.dialogs,watchedTexts:lesson.watchedTexts,webContent:lesson.tutorial != nil,watchingFolderPicker:watchingFolder)
            let file=lesson.id == "profit" ? url.map{ProfitVerifier.read($0)}:nil
            let textFile=lesson.id == "text" ? url.map{TextVerifier.read($0)}:nil
            DispatchQueue.main.async {
                self.scanBusy=false
                guard token==self.generation,scannedStep == self.tutorialSession?.index,!self.paused,!self.assisting else{return}
                if let pack = lesson.tutorial {
                    guard self.tutorialSourceIsCurrent() else {
                        self.inspectSetup()
                        self.invalidateTutorialObservation()
                        self.onUpdate?()
                        return
                    }
                    if pack.exploresInterface {
                        self.tutorialInterface = WorkBuddyInterface.explore(obs,windowTitle:pack.windowTitle)
                    } else {
                        let hasExerciseMessage = self.tutorialSession.map {
                            pack.conversationMarker.find(in: obs.tutorialContent(), run: $0.run) != nil
                        } ?? false
                        self.tutorialInterface = WorkBuddyInterface.inspect(obs,windowTitle:pack.windowTitle,hasExerciseMessage:hasExerciseMessage)
                    }
                }
                self.observation=obs;self.count=obs.items.count
                if let file {self.snapshot=file}
                if let textFile {self.textSnapshot=textFile}
                if lesson.id == "sort" {
                    let selected=(1...6).flatMap{r in ["A","B","C"].compactMap{SortingLesson.cell("\($0)\(r)",in:obs.items)}}.filter{$0.selected}.count
                    if selected == 18 {self.selectionConfirmed=true}
                }
                let stillRelevant = self.isPracticeFrontmost(app)
                let isWorkBuddyChooser = obs.folderPanelOpen && watchingFolder &&
                    NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.appkit.xpc.openAndSavePanelService"
                self.refreshGuidance(allowAdvance:stillRelevant || isWorkBuddyChooser)
                if let pack=self.tutorial,let session=self.tutorialSession {
                    if let issue = session.controlIssue(in: obs, pack: pack) ?? self.tutorialInterface.message {
                        self.diagnosticStatus = issue
                    } else {
                        self.diagnosticStatus = session.ready(obs,pack:pack,evidence:self.featureEvidence)
                            ? "已识别本步结果。" : "已读到 WorkBuddy，等待本步操作。"
                    }
                }
                self.status=lesson.tutorial != nil ? "只读取 WorkBuddy 当前窗口；切到其他软件时隐藏标记。":self.observationGate != .ready ? self.observationGate.message:isForeground ? "正在观察本次练习 · 每秒更新":"练习不在前台，标记已隐藏；切回即可继续。"
                self.onUpdate?()
            }
        }
    }
    func verify(){
        if tutorial != nil {confirmTutorial();return}
        guard previewStep==nil,!assisting,let exercise else{return}
        guard observationGate == .ready else {rescueMessage="请先结束输入并回到表格，再保存和检查。当前进度已保留。";return}
        if activeLesson == "profit" {
            snapshot=ProfitVerifier.read(exercise);let checked=ProfitVerifier.check(snapshot)
            saved=checked.success;result=checked.message;repair=checked.success ? nil:checked
        } else if activeLesson == "text" {
            textSnapshot=TextVerifier.read(exercise);let checked=TextVerifier.check(textSnapshot)
            saved=checked.success;result=checked.message;repair=checked.success ? nil:checked
        } else {let checked=SheetVerifier.verify(exercise);saved=checked.success;result=checked.message}
        if saved && !history.summary.isEmpty {result += "\n"+history.summary+"。结果正确不代表这些步骤已经独立掌握。"}
        refreshGuidance();onUpdate?()
    }
    func recognize(){
        guard tutorial == nil, let app = runningLessonApp else { return }
        guard CGPreflightScreenCaptureAccess() else {
            status="本地文字识别需要“屏幕与系统音频录制”权限。授予后重开助手；控件引导仍可单独使用。"
            CGRequestScreenCaptureAccess();return
        }
        reading=true
        Task {
            do {
                let (image,frame)=try await ScreenReader.capture(pid:app.processIdentifier,documentName:self.exercise?.lastPathComponent ?? "")
                let results=try ScreenReader.textItems(image:image,frame:frame)
                await MainActor.run{self.ocr=results;self.ocrCount=results.count;self.map=true;self.reading=false;self.status="本地识别到 \(results.count) 处文字；只用于界面地图。";self.onUpdate?()}
            } catch {await MainActor.run{self.reading=false;self.status=error.localizedDescription}}
        }
    }
    func export(){
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("LibreOfficeCoach",isDirectory:true)
        try? FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        let diagnosticItems:[UIItem]
        if let pack=tutorial,let session=tutorialSession {
            let selectors=pack.steps.flatMap{step in (step.target.map{[$0]} ?? [])+step.conditions.map(\.selector)}
            diagnosticItems=observation.items.filter{item in selectors.contains{$0.matches(item,run:session.run)}}
        } else {diagnosticItems=observation.items+ocr}
        if let data=try? encoder.encode(diagnosticItems){try? data.write(to:base.appendingPathComponent("控件诊断.json"))}
        let metadata:[String:Any]=["complete":observation.complete,"count":observation.items.count,"roles":Dictionary(grouping:observation.items,by:{$0.role}).mapValues{$0.count}]
        if let data=try? JSONSerialization.data(withJSONObject:metadata,options:.prettyPrinted){try? data.write(to:base.appendingPathComponent("控件诊断-meta.json"))}
        if let exercise {try? result.write(to:base.appendingPathComponent("检查结果.txt"),atomically:true,encoding:.utf8);status="诊断已保存在 \(base.path)；练习：\(exercise.lastPathComponent)"}
        NSWorkspace.shared.open(base)
    }
}

struct LegacyCoachView:View {
    @ObservedObject var model:CoachModel
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack{
                Image(systemName:"sparkle.magnifyingglass").foregroundStyle(Color.green)
                Text("Clicktern · 实景教学").font(.system(size:15,weight:.semibold))
                Spacer()
                Button(action:{NSApp.terminate(nil)}){Image(systemName:"xmark").foregroundStyle(.secondary)}.buttonStyle(.plain).help("退出助手")
            }
            Picker("练习",selection:$model.selectedLesson){ForEach(LessonCatalog.lessons){lesson in Text(lesson.title).tag(lesson.id)}}.pickerStyle(.menu)
            if !model.trusted{
                Text("请在辅助功能中开启「Clicktern」。").font(.system(size:12)).foregroundStyle(.orange)
                Button("打开辅助功能设置",action:model.permission).buttonStyle(.bordered)
            }
            if !model.started {
                Text(LessonCatalog.definition(model.selectedLesson).title).font(.system(size:27,weight:.bold)).lineSpacing(4)
                Text(LessonCatalog.definition(model.selectedLesson).summary).font(.system(size:17)).lineSpacing(5)
                Divider()
                Label(model.trusted ? "控件读取权限已开启":"需要开启辅助功能权限",systemImage:model.trusted ? "checkmark.circle.fill":"hand.raised").font(.system(size:15)).foregroundStyle(model.trusted ? Color.green:Color.primary)
                Text("辅助功能权限用于读取按钮、选区和位置。教学识别在本机进行；在其他 AI 工具发送任务时，会使用该工具的服务与额度。").font(.system(size:13)).foregroundStyle(.secondary).lineSpacing(4)
                if !model.trusted{Button("打开辅助功能设置",action:model.permission).buttonStyle(.bordered).controlSize(.large)}
                Button("打开练习，开始教学",action:model.start).buttonStyle(.borderedProminent).tint(.green).controlSize(.large).disabled(!model.trusted)
            } else {
                if let exercise=model.exercise {
                    HStack(alignment:.top){
                        Text(model.tutorialSession.map{"本次练习：\($0.run)"} ?? "当前文件：\(exercise.lastPathComponent)").font(.system(size:11)).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                        Spacer()
                        Button("回到这份练习",action:model.returnToExercise).font(.system(size:12)).disabled(model.assisting)
                    }
                }
                HStack{
                    Text("\(model.guidance.number) / \(model.definition.total)").font(.system(size:13,weight:.bold,design:.rounded)).foregroundStyle(.green)
                    ProgressView(value:Double(model.guidance.number),total:Double(model.definition.total)).tint(.green)
                    Button(model.paused ? "继续":"暂停"){model.assistTask?.cancel();model.paused.toggle();model.onUpdate?()}.buttonStyle(.plain).font(.system(size:13))
                }
                Text(model.paused ? "教学已暂停":model.guidance.title).font(.system(size:25,weight:.bold))
                Text(model.paused ? "点“继续”恢复窗口上的指引。":model.guidance.instruction).font(.system(size:14)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if model.tutorialStep?.example != nil,model.previewStep==nil,!model.paused {
                    Button("复制示例",action:model.copyTutorialExample).buttonStyle(.borderedProminent)
                }
                HStack(alignment:.top,spacing:7){Image(systemName:"eye");Text(model.guidance.evidence).fixedSize(horizontal:false,vertical:true)}.font(.system(size:12)).foregroundStyle(.secondary).padding(10).frame(maxWidth:.infinity,alignment:.leading).background(Color.green.opacity(0.07)).clipShape(RoundedRectangle(cornerRadius:8))
                if model.previewStep != nil {
                    Label("仅预览 · 未计为完成",systemImage:"book").foregroundStyle(.orange)
                    Button("回到实操",action:model.resumePractice).buttonStyle(.borderedProminent)
                    Button("继续看下一步"){model.skip()}.disabled(model.guidance.number>=model.definition.total)
                } else if model.tutorial != nil && !model.saved {
                    if let confirmation=model.tutorialStep?.confirmation {
                        Button(confirmation,action:model.confirmTutorial).buttonStyle(.borderedProminent).disabled(!model.canConfirmTutorial)
                    }
                    HStack {
                        Button(model.alternative ? "原来的提示":"换一种方法",action:model.toggleAlternative)
                        Button("先看下一步"){model.skip()}
                    }.buttonStyle(.bordered)
                } else if !model.saved {
                    if model.stalled {Text("卡住也没关系，可以换个方法，或让我帮你。 ").font(.system(size:13)).foregroundStyle(.orange)}
                    HStack{
                        Button(model.alternative ? "原来的提示":"换一种方法",action:model.toggleAlternative)
                        Button("帮我完成"){model.assist()}.disabled(model.assistancePlan==nil || model.assisting || model.paused || !model.trusted)
                    }.buttonStyle(.bordered).controlSize(.large)
                    HStack{
                        Button(model.assistancePlan == nil ? "跳过，先看后面":"跳过本步（代做准备）"){model.skip()}.disabled(model.assisting || model.paused)
                        if model.assisting {Button("停止代操作"){model.assistTask?.cancel()}.foregroundStyle(.red)}
                    }.font(.system(size:12))
                    if model.repair != nil {Button("返回正常教学",action:model.resumePractice)}
                    if model.assistancePlan==nil && !model.assisting {Text("这一步暂不支持代操作；可查看提示或先预览后面。").font(.system(size:11)).foregroundStyle(.secondary)}
                }
                if !model.rescueMessage.isEmpty{Text(model.rescueMessage).font(.system(size:12)).foregroundStyle(.blue).fixedSize(horizontal:false,vertical:true)}
                if !model.history.summary.isEmpty{Text(model.history.summary).font(.system(size:11)).foregroundStyle(.secondary)}
                if !model.result.isEmpty{Text(model.result).font(.system(size:14)).foregroundStyle(model.saved ? .green:.orange).fixedSize(horizontal:false,vertical:true)}
                HStack{
                    if model.tutorial == nil {Button("检查结果",action:model.verify).disabled(model.previewStep != nil || model.assisting).buttonStyle(.borderedProminent).tint(.green).controlSize(.large)}
                    Button(model.selectedLesson == model.activeLesson ? "新开一份练习":"开始所选练习",action:model.start).disabled(model.assisting).buttonStyle(.bordered).controlSize(.large)
                }
                Divider()
                if model.tutorial == nil {HStack{
                    Toggle("显示控件地图",isOn:$model.map).toggleStyle(.checkbox).onChange(of:model.map){model.onUpdate?()}
                    Spacer();Text("\(model.count) 个控件").foregroundStyle(.secondary)
                }.font(.system(size:12))}
                if model.tutorial == nil {HStack{
                    Button(model.reading ? "正在识别…":"本地识别画面文字",action:model.recognize).disabled(model.reading)
                    Spacer();Button("导出诊断",action:model.export)
                }.font(.system(size:12)).buttonStyle(.link)}
                else {HStack{Text("已读取 \(model.count) 个控件 · 本机识别");Spacer();Button("导出本课诊断",action:model.export).buttonStyle(.link)}.font(.system(size:11)).foregroundStyle(.secondary)}
            }
            Text(model.status).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(3)
        }.padding(24).frame(width:344).background(Color(nsColor:.windowBackgroundColor)).preferredColorScheme(.light)
    }
}

final class HintDrawing:NSView {
    var targets:[UIItem]=[]
    var focus:UIItem?
    var documentRect:CGRect = .zero
    override var isFlipped:Bool{true}
    override func draw(_ dirtyRect:NSRect){
        guard let window else{return}
        let global=CoordinateSpace.appKit(window.frame)
        func local(_ rect:CGRect)->CGRect {rect.offsetBy(dx:-global.minX,dy:-global.minY)}
        for item in targets.prefix(180) where item.rect.width>4 && item.rect.height>4 && item.rect.width<600 && item.rect.height<150 {
            let box=local(item.rect)
            NSColor.systemBlue.withAlphaComponent(0.5).setStroke()
            let p=NSBezierPath(roundedRect:box,xRadius:3,yRadius:3);p.lineWidth=1;p.stroke()
        }
        if let focus {
            let box=local(focus.rect).insetBy(dx:-5,dy:-5)
            NSColor.systemGreen.setStroke()
            let outline=NSBezierPath(roundedRect:box,xRadius:6,yRadius:6)
            outline.lineWidth=4;outline.stroke()
        }
    }
}

final class CoachPanel:NSPanel {override var canBecomeKey:Bool{true};override var canBecomeMain:Bool{false}}
final class AppDelegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    let model=CoachModel()
    var panel:CoachPanel!
    var overlay:NSWindow!
    let drawing=HintDrawing()
    private var host: NSHostingController<CoachView>!
    private var statusItem: NSStatusItem?
    private var updatePending = false
    private var isProgrammaticMove = false
    private var didAttemptGentleYieldRun: String?

    private func activeCursorScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func screenForDocument(_ docAppKit: CGRect) -> NSScreen? {
        let screens = NSScreen.screens
        if let idx = BubbleLayout.screenIndex(for: docAppKit, in: screens.map(\.visibleFrame)) {
            return screens[idx]
        }
        return activeCursorScreen()
    }

    private func setPanelFrameProgrammatically(_ frame: CGRect) {
        guard frame != panel.frame else { return }
        isProgrammaticMove = true
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        isProgrammaticMove = false
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: "Clicktern")
            button.toolTip = "Clicktern \(ProductInfo.current.version) · 开源实景教学"
        }
        let menu = NSMenu()
        let redock = NSMenuItem(title: "回到右侧停靠", action: #selector(dockBesideWorkBuddy), keyEquivalent: "")
        redock.target = self
        menu.addItem(redock)
        let summon = NSMenuItem(title: "把面板召回当前屏幕", action: #selector(summonToCurrentScreen), keyEquivalent: "")
        summon.target = self
        menu.addItem(summon)
        let home = NSMenuItem(title: "回到选课首页", action: #selector(openHomeOnCurrentScreen), keyEquivalent: "")
        home.target = self
        menu.addItem(home)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 Clicktern", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
    }

    @objc func dockBesideWorkBuddy() {
        model.collapsed = false
        model.userDraggedPanel = false
        didAttemptGentleYieldRun = nil
        panel.orderFrontRegardless()
        scheduleUpdate()
    }

    @objc func summonToCurrentScreen() {
        model.collapsed = false
        model.userDraggedPanel = false
        if let screen = activeCursorScreen() {
            let f = screen.visibleFrame
            let size = panel.frame.size
            let target = CGRect(x: f.maxX - size.width - 16, y: f.maxY - size.height - 20, width: size.width, height: size.height)
            setPanelFrameProgrammatically(BubbleLayout.fit(target, in: f))
        }
        panel.alphaValue = 0.96
        panel.makeKeyAndOrderFront(nil)
        if !model.isAgentTestMode {
            NSApp.activate(ignoringOtherApps: true)
        }
        scheduleUpdate()
    }

    @objc func openHomeOnCurrentScreen() {
        model.showHelp = false
        model.paused = true
        model.showingHome = true
        model.collapsed = false
        model.userDraggedPanel = false
        summonToCurrentScreen()
    }

    private func applyPanelOpacity(animated: Bool = true) {
        let crispSurface = model.showingHome || !model.started || model.showHelp || !model.trusted || model.isDockedOutside
        let targetAlpha: CGFloat = crispSurface
            ? (model.hovering ? 0.98 : 0.94)
            : (model.hovering ? 0.95 : 0.72)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                panel.animator().alphaValue = targetAlpha
            }
        } else {
            panel.alphaValue = targetAlpha
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticMove else { return }
        if !model.userDraggedPanel {
            model.userDraggedPanel = true
        }
        if !model.observation.window.isEmpty {
            let docAppKit = CoordinateSpace.appKit(model.observation.window)
            let outside = !panel.frame.intersects(docAppKit)
            if model.isDockedOutside != outside {
                model.isDockedOutside = outside
            }
            let mode: DockPlacementMode = outside
                ? (panel.frame.minX >= docAppKit.maxX ? .outsideRight : .outsideLeft)
                : .insideFallback
            if model.dockMode != mode {
                model.dockMode = mode
            }
        }
        applyPanelOpacity(animated: true)
    }

    func applicationDidFinishLaunching(_ notification:Notification){
        if !model.isAgentTestMode,
           let other=NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "dev.samuel.realitycoach").first(where:{$0.processIdentifier != ProcessInfo.processInfo.processIdentifier}) {
            other.activate(options:[.activateAllWindows]);NSApp.terminate(nil);return
        }
        NSApp.setActivationPolicy(.regular)
        let appMenu=NSMenu();let root=NSMenuItem();appMenu.addItem(root)
        let submenu=NSMenu();submenu.addItem(withTitle:"退出 Clicktern",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");root.submenu=submenu;NSApp.mainMenu=appMenu
        panel=CoachPanel(contentRect:CGRect(x:0,y:0,width:CoachView.panelWidth,height:180),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title="Clicktern";panel.isMovableByWindowBackground=true;panel.hidesOnDeactivate=false
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=true
        panel.level = .floating;panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];panel.isReleasedWhenClosed=false
        panel.delegate = self
        host=NSHostingController(rootView:CoachView(model:model))
        host.sizingOptions=[]
        panel.contentViewController=host
        if let screen=activeCursorScreen() {
            let f=screen.visibleFrame
            let initial=CGRect(x:f.maxX-CoachView.panelWidth-16,y:f.maxY-200,width:CoachView.panelWidth,height:180)
            setPanelFrameProgrammatically(BubbleLayout.fit(initial, in: f))
        }
        overlay=NSWindow(contentRect:NSScreen.main?.frame ?? .zero,styleMask:.borderless,backing:.buffered,defer:false)
        overlay.isOpaque=false;overlay.backgroundColor = .clear;overlay.hasShadow=false;overlay.ignoresMouseEvents=true;overlay.level = .floating;overlay.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];overlay.contentView=drawing
        setupStatusItem()
        model.onUpdate={[weak self] in self?.scheduleUpdate()}
        model.onHoverChanged={[weak self] _ in self?.applyPanelOpacity(animated: true)}
        model.onRedockRequested={[weak self] in self?.dockBesideWorkBuddy()}
        update()
        applyPanelOpacity(animated: false)
        if model.isAgentTestMode {
            panel.orderFrontRegardless()
            if let lessonID = model.agentTestLessonID {
                model.selectHomeCourse(lessonID)
                model.start()
                model.tick()
            }
        } else {
            panel.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        }
        if Bundle.main.bundleIdentifier == "dev.samuel.realitycoach.development",
           CommandLine.arguments.contains("--verify-workbuddy-permission") {
            model.permission()
        }
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        summonToCurrentScreen()
        return true
    }

    // SwiftUI first lays out the new step or help page, then AppKit sizes its window.
    private func scheduleUpdate() {
        guard !updatePending else {return}
        updatePending=true
        DispatchQueue.main.async { [weak self] in
            guard let self else {return}
            self.updatePending=false
            self.update()
        }
    }

    private func writeAgentTestState(docFrame: CGRect?, targetFrame: CGRect?, screenVisible: CGRect?) {
        guard model.isAgentTestMode, let outURL = model.agentStateOutputURL else { return }
        func dict(_ r: CGRect?) -> [String: Double]? {
            guard let r else { return nil }
            return ["x": Double(r.origin.x), "y": Double(r.origin.y), "width": Double(r.size.width), "height": Double(r.size.height)]
        }
        let overlapRect = docFrame.map { panel.frame.intersection($0) }
        let overlapArea: Double = {
            guard let o = overlapRect, !o.isEmpty else { return 0 }
            return Double(o.width * o.height)
        }()
        var payload: [String: Any] = [
            "version": ProductInfo.current.version,
            "build": ProductInfo.current.build,
            "trusted": model.trusted,
            "lesson": model.activeLesson,
            "stepIndex": model.tutorialSession?.index ?? -1,
            "stepTitle": model.guidance.title,
            "dockMode": model.dockMode.rawValue,
            "isDockedOutside": model.isDockedOutside,
            "overlapsDocument": overlapArea > 0.5,
            "overlapArea": overlapArea,
            "overlayVisible": overlay.isVisible,
            "panelFrame": dict(panel.frame) ?? [:],
            "observationComplete": model.observation.complete,
            "observationCount": model.observation.items.count
        ]
        if let d = dict(docFrame) { payload["documentFrame"] = d }
        if let t = dict(targetFrame) { payload["targetFrame"] = t }
        if let s = dict(screenVisible) { payload["screenVisibleFrame"] = s }
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: outURL, options: .atomic)
        }
    }

    func update(){
        let hasLiveDocument = !model.observation.window.isEmpty && Date().timeIntervalSince(model.observation.timestamp) < 6
        let docAppKit: CGRect? = hasLiveDocument ? CoordinateSpace.appKit(model.observation.window) : nil
        let targetScreen: NSScreen? = docAppKit.flatMap { screenForDocument($0) } ?? panel.screen ?? activeCursorScreen() ?? NSScreen.main
        let visibleFrame = targetScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        host.view.layoutSubtreeIfNeeded()
        let measured = host.sizeThatFits(in: CGSize(width: CoachView.panelWidth, height: visibleFrame.height))
        let desiredSize = CGSize(
            width: max(CoachView.panelWidth, ceil(measured.width)),
            height: max(60, ceil(measured.height))
        )

        let relevant = model.isPracticeFrontmost(model.runningLessonApp)
        let activePractice = model.started && !model.showingHome && !model.paused
        let rawTarget = model.guidance.target
        let validTarget: UIItem? = {
            guard relevant, activePractice, (model.trusted || model.isAgentTestMode),
                  model.observation.complete, hasLiveDocument,
                  let t = rawTarget, t.rect.width > 0, t.rect.height > 0,
                  model.observation.window.intersects(t.rect) else { return nil }
            return t
        }()
        let targetAppKit = validTarget.map { CoordinateSpace.appKit($0.rect.intersection(model.observation.window)) }

        if activePractice, let doc = docAppKit {
            let placement = BubbleLayout.docked(document: doc, target: targetAppKit, screen: visibleFrame, size: desiredSize)

            // One-time gentle yield when WorkBuddy fills a wide normal window leaving no exterior dock space.
            if !model.userDraggedPanel && placement.mode == .insideFallback && !model.isAgentTestMode {
                let runKey = model.tutorialSession?.run ?? model.activeLesson
                if didAttemptGentleYieldRun != runKey {
                    didAttemptGentleYieldRun = runKey
                    if let yieldAppKit = BubbleLayout.gentleYieldFrame(document: doc, screen: visibleFrame, panelWidth: desiredSize.width),
                       let app = model.runningLessonApp,
                       let title = model.tutorial?.windowTitle {
                        let quartzFrame = CoordinateSpace.quartz(yieldAppKit)
                        let pid = app.processIdentifier
                        model.queue.async {
                            _ = AccessibilityReader.applyGentleYield(pid: pid, documentName: title, toQuartzFrame: quartzFrame)
                        }
                    }
                }
            }

            if !model.userDraggedPanel {
                setPanelFrameProgrammatically(placement.frame)
                if model.dockMode != placement.mode { model.dockMode = placement.mode }
                if model.isDockedOutside != placement.isOutsideDocument { model.isDockedOutside = placement.isOutsideDocument }
            } else {
                let resized = CGRect(
                    x: panel.frame.minX,
                    y: panel.frame.maxY - desiredSize.height,
                    width: desiredSize.width,
                    height: desiredSize.height
                )
                setPanelFrameProgrammatically(BubbleLayout.fit(resized, in: visibleFrame))
                let outside = !panel.frame.intersects(doc)
                let mode: DockPlacementMode = outside
                    ? (panel.frame.minX >= doc.maxX ? .outsideRight : .outsideLeft)
                    : .insideFallback
                if model.isDockedOutside != outside { model.isDockedOutside = outside }
                if model.dockMode != mode { model.dockMode = mode }
            }
        } else {
            let resized = CGRect(
                x: panel.frame.minX,
                y: panel.frame.maxY - desiredSize.height,
                width: desiredSize.width,
                height: desiredSize.height
            )
            setPanelFrameProgrammatically(BubbleLayout.fit(resized, in: visibleFrame))
            if !model.isDockedOutside { model.isDockedOutside = true }
            if model.dockMode != .outsideRight { model.dockMode = .outsideRight }
        }

        // Keep the companion panel reachable while apps change focus; only the green click-through
        // highlight belongs exclusively inside WorkBuddy.
        if !panel.isVisible { panel.orderFrontRegardless() }
        applyPanelOpacity(animated: false)

        if let target = validTarget, let overlayFrame = docAppKit {
            if overlay.frame != overlayFrame { overlay.setFrame(overlayFrame, display: false) }
            drawing.focus = target
            drawing.documentRect = model.observation.window
            drawing.targets = []
            drawing.needsDisplay = true
            if !overlay.isVisible { overlay.orderFrontRegardless() }
        } else {
            overlay.orderOut(nil)
        }

        writeAgentTestState(docFrame: docAppKit, targetFrame: targetAppKit, screenVisible: visibleFrame)
    }
}

@main enum Main {
    static func main(){let app=NSApplication.shared;let delegate=AppDelegate();app.delegate=delegate;withExtendedLifetime(delegate){app.run()}}
}
