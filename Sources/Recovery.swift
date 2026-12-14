import AppKit
import ApplicationServices

struct AssistancePlan:Equatable {
    enum Kind:String {case select,fill}
    var kind:Kind
    var range:String
    var addresses:[String]
    var expected:[Double]
    var allowed:Bool {
        let known:[String:[String]]=["D2:D5":ProfitLesson.profitRange,"E2:E5":ProfitLesson.marginRange,"A1:D5":ProfitLesson.chartRange,"A1:C6":(1...6).flatMap{r in ["A","B","C"].map{"\($0)\(r)"}}]
        guard known[range]==addresses else{return false}
        return kind == .select || (range=="D2:D5" && expected==ProfitVerifier.profit) || (range=="E2:E5" && expected==ProfitVerifier.margin)
    }
    var label:String {kind == .select ? "选中 \(range)":"向下填充 \(range)"}
    static func make(lesson:String,guidance:Guidance,observation:Observation)->AssistancePlan? {
        guard !observation.items.isEmpty,observation.activeTitle==observation.title else{return nil}
        if lesson=="sort",guidance.number==1 {
            return .init(kind:.select,range:"A1:C6",addresses:(1...6).flatMap{r in ["A","B","C"].map{"\($0)\(r)"}},expected:[])
        }
        guard lesson=="profit" else{return nil}
        switch guidance.number {
        case 2,3: return .init(kind:guidance.number==2 ? .select:.fill,range:"D2:D5",addresses:ProfitLesson.profitRange,expected:ProfitVerifier.profit)
        case 5,6:return .init(kind:guidance.number==5 ? .select:.fill,range:"E2:E5",addresses:ProfitLesson.marginRange,expected:ProfitVerifier.margin)
        case 7 where !UIQuery.selected(ProfitLesson.marginRange,in:observation):return .init(kind:.select,range:"E2:E5",addresses:ProfitLesson.marginRange,expected:[])
        case 9 where !UIQuery.selected(ProfitLesson.chartRange,in:observation):return .init(kind:.select,range:"A1:D5",addresses:ProfitLesson.chartRange,expected:[])
        default:return nil
        }
    }
    func verified(in o:Observation)->Bool {
        if kind == .select{return UIQuery.selected(addresses,in:o)}
        return zip(addresses,expected).allSatisfy {address,number in
            guard let value=UIQuery.numeric(UIQuery.cell(address,in:o)?.value ?? "") else{return false}
            return abs(value-number)<0.000001
        }
    }
}

struct PracticeRecord:Codable {
    var step:Int
    var mode:String
    var action:String
    var date:Date=Date()
}

struct PracticeHistory:Codable {
    var records:[PracticeRecord]=[]
    mutating func record(step:Int,mode:String,action:String){records.append(.init(step:step,mode:mode,action:action))}
    var summary:String {
        let assisted=Set(records.filter{$0.mode=="assisted"}.map{$0.step}).sorted()
        let skipped=Set(records.filter{$0.mode=="skipped" || $0.mode=="preview"}.map{$0.step}).sorted()
        return [assisted.isEmpty ? "":"助手代做：第 \(assisted.map(String.init).joined(separator:"、")) 步",skipped.isEmpty ? "":"跳过未练：第 \(skipped.map(String.init).joined(separator:"、")) 步"].filter{!$0.isEmpty}.joined(separator:"；")
    }
}

enum RecoveryGuidance {
    static func selectionRange(lesson:String,step:Int)->[String]? {
        if lesson=="sort" && step==1{return (1...6).flatMap{r in ["A","B","C"].map{"\($0)\(r)"}}}
        guard lesson=="profit" else{return nil}
        switch step{case 2,3:return ProfitLesson.profitRange;case 5,6,7:return ProfitLesson.marginRange;case 9:return ProfitLesson.chartRange;default:return nil}
    }
    static func alternate(_ g:Guidance,lesson:String,in o:Observation)->Guidance {
        var out=g
        if let addresses=selectionRange(lesson:lesson,step:g.number),!UIQuery.selected(addresses,in:o),let first=addresses.first,let last=addresses.last {
            let range=first+":"+last
            out.title="不用拖鼠标：用地址框选区"
            out.instruction="点击绿色框中的地址框（现在显示 \(UIQuery.currentAddress(in:o))），按 ⌘A，输入 \(range)，再按 Return。"
            out.target=UIQuery.id("pos_window",in:o)
            out.evidence=UIQuery.selectionEvidence(addresses,in:o)
        } else {
            out.instruction=g.instruction+"\n"+g.why
        }
        return out
    }
    static func preview(lesson:String,step:Int)->Guidance {
        let profit=["点击 D2，输入 =B2-C2，按 Return。","选中 D2:D5；地址框输入 D2:D5 后回车也可以。","保持 D2:D5 选中，按 ⌘D 向下填充。","点击 E2，输入 =D2/B2，按 Return。","选中 E2:E5。","保持 E2:E5 选中，按 ⌘D。","选中 E2:E5，点击工具栏的 %。","D6 输入 =SUM(D2:D5)，按 Return。","选中 A1:D5，点击 Chart。","图表向导选 Column、普通二维，点击 Next。","确认范围 A1:D5、按列组织、首行与首列作为标签。","确认 Revenue、Cost、Profit 三组系列，点击 Next。","标题输入 Revenue, cost and profit；Y axis 输入 CNY。","点击 Finish 完成图表。","按 ⌘S，回到实操后检查保存结果。","课程说明到这里结束；回到实操才能检查结果。"]
        let sort=["选中 A1:C6，包括表头和所有数据。","点击 Sort 打开排序窗口。","保留表头，排序列选 Sales。","选择 Descending（降序）。","点击 OK 应用排序。","按 ⌘S 保存，再检查结果。","说明结束；回到实操检查整行对应关系。"]
        let text=["只选中 Weekly Brief 这行标题。","点击 B 加粗。","在字号框输入 24，并回车。","按 ⌘S，检查实际保存字号。","选中三行正文，不包含标题。","在列表样式菜单选择 •。","按 ⌘S，回到实操检查结果。","说明结束；回到实操检查实际格式。"]
        let steps=lesson=="profit" ? profit:lesson=="text" ? text:sort
        let n=max(1,min(step,steps.count))
        return .init(number:n,title:"预览第 \(n) 步",instruction:steps[n-1],why:"",target:nil,evidence:"正在看后续说明，没有修改文稿，也没有把跳过的步骤记成完成。")
    }
}

/// Only selection and fill-down in the generated Calc exercise are supported.
/// All input is addressed to its PID; validate the document and focus before every event.
@MainActor final class SelectionAssistant {
    enum Failure:LocalizedError {
        case stopped(String)
        var errorDescription:String? {if case .stopped(let s)=self{return s};return nil}
    }
    static func execute(_ plan:AssistancePlan,lesson:LessonDefinition,exercise:URL) async throws -> Observation {
        guard plan.allowed else{throw Failure.stopped("这个操作不在当前课程支持的范围内，已停止。") }
        let root=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("LibreOfficeCoach/Exercises").standardizedFileURL.path+"/"
        guard exercise.standardizedFileURL.path.hasPrefix(root),exercise.pathExtension=="fods",lesson.bundleID=="org.libreoffice.script" else {throw Failure.stopped("这份文件不属于当前练习，已停止代操作。")}
        guard let running=NSRunningApplication.runningApplications(withBundleIdentifier:lesson.bundleID).first(where:{$0.bundleURL?.path==lesson.appPath}) else{throw Failure.stopped("请先打开 LibreOffice 的本次练习。")}
        let app=AXUIElementCreateApplication(running.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.2)
        func validate()throws {
            try Task.checkCancellation()
            guard let raw=AccessibilityReader.attribute(app,kAXFocusedWindowAttribute),CFGetTypeID(raw)==AXUIElementGetTypeID(),AccessibilityReader.string(raw as! AXUIElement,kAXTitleAttribute)==exercise.lastPathComponent else {throw Failure.stopped("当前不是这份练习窗口。请切回练习，再点一次；不会操作别的文件。")}
        }
        func read()->Observation {AccessibilityReader.read(pid:running.processIdentifier,documentName:exercise.lastPathComponent,dialogs:lesson.dialogs)}
        try validate()
        let before=read()
        guard let box=UIQuery.id("pos_window",in:before),box.enabled else{throw Failure.stopped("地址框暂时不能操作。请先按 Return 结束单元格输入，或关闭当前弹窗。")}
        if plan.kind == .fill {
            guard let first=plan.addresses.first,let value=UIQuery.numeric(UIQuery.cell(first,in:before)?.value ?? ""),let expected=plan.expected.first,abs(value-expected)<0.000001 else{throw Failure.stopped("第一格的计算还不正确，先检查第一条公式；这次没有填充。")}
        }
        running.activate(options:[])
        try await Task.sleep(nanoseconds:250_000_000)
        try validate()
        func focused()->AXUIElement? {
            guard let raw=AccessibilityReader.attribute(app,kAXFocusedUIElementAttribute),CFGetTypeID(raw)==AXUIElementGetTypeID() else{return nil}
            return (raw as! AXUIElement)
        }
        func inNameBox()->Bool {
            guard var e=focused() else{return false}
            for _ in 0..<5 {
                if AccessibilityReader.string(e,kAXIdentifierAttribute)=="pos_window" {return true}
                guard let p=AccessibilityReader.attribute(e,kAXParentAttribute),CFGetTypeID(p)==AXUIElementGetTypeID() else{return false}
                e=p as! AXUIElement
            }
            return false
        }
        // Resolve the address field afresh; never use a cached screen coordinate.
        var nodes=AccessibilityReader.elements(app,kAXWindowsAttribute,limit:30).filter{AccessibilityReader.string($0,kAXTitleAttribute)==exercise.lastPathComponent}
        var cursor=0;var nameBox:AXUIElement?
        while cursor<nodes.count && cursor<700 {
            let e=nodes[cursor];cursor += 1
            if AccessibilityReader.string(e,kAXIdentifierAttribute)=="pos_window" {nameBox=e;break}
            nodes += AccessibilityReader.elements(e,kAXChildrenAttribute,limit:100)
        }
        guard let nameBox else{throw Failure.stopped("没有找到地址框，已停止；你仍可用手动方法或预览后续。")}
        let field=AccessibilityReader.elements(nameBox,kAXChildrenAttribute).first ?? nameBox
        AXUIElementSetAttributeValue(field,kAXFocusedAttribute as CFString,kCFBooleanTrue)
        try await Task.sleep(nanoseconds:120_000_000)
        try validate()
        guard inNameBox() else{throw Failure.stopped("地址框没有真正获得输入焦点，已停止，避免把地址写进单元格。")}
        func key(_ code:CGKeyCode,flags:CGEventFlags=[])throws {
            try validate()
            // Events go only to this PID. Global foreground may change without changing its scoped field focus.
            guard let down=CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:true),let up=CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:false) else{throw Failure.stopped("无法发送按键，已停止。")}
            down.flags=flags;up.flags=flags;down.postToPid(running.processIdentifier);up.postToPid(running.processIdentifier)
        }
        try key(0,flags:.maskCommand)
        try await Task.sleep(nanoseconds:80_000_000)
        try validate();guard inNameBox() else{throw Failure.stopped("地址框焦点丢失，已停止输入。")}
        let unicode=Array(plan.range.utf16)
        guard let down=CGEvent(keyboardEventSource:nil,virtualKey:0,keyDown:true),let up=CGEvent(keyboardEventSource:nil,virtualKey:0,keyDown:false) else{throw Failure.stopped("无法输入地址。")}
        unicode.withUnsafeBufferPointer {buffer in down.keyboardSetUnicodeString(stringLength:unicode.count,unicodeString:buffer.baseAddress!);up.keyboardSetUnicodeString(stringLength:unicode.count,unicodeString:buffer.baseAddress!)}
        down.flags=[];up.flags=[];down.postToPid(running.processIdentifier);up.postToPid(running.processIdentifier)
        try await Task.sleep(nanoseconds:100_000_000)
        try validate();guard inNameBox() else{throw Failure.stopped("输入焦点发生变化，已停止确认。")}
        try key(36)
        var selected=Observation()
        for _ in 0..<12 {
            try await Task.sleep(nanoseconds:150_000_000);try validate();selected=read()
            if UIQuery.selected(plan.addresses,in:selected){break}
        }
        guard UIQuery.selected(plan.addresses,in:selected) else{throw Failure.stopped("没有确认选中 \(plan.range)，未记为完成。可重试或用另一种方法。")}
        if plan.kind == .select{return selected}
        guard !inNameBox() else{throw Failure.stopped("焦点仍在地址框，未执行填充。")}
        try key(2,flags:.maskCommand)
        for _ in 0..<12 {
            try await Task.sleep(nanoseconds:150_000_000);try validate();let after=read()
            if plan.verified(in:after){return after}
        }
        throw Failure.stopped("已尝试填充，但结果未通过核对，没有记为完成。请查看单元格或撤销重试。")
    }
}
