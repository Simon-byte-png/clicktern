import Foundation

/// Missing controls are unknown, not blank cells. Calc removes its cells while
/// a formula is being edited, and exposes them again only after commit/cancel.
enum ObservationGate: Equatable {
    case ready, editing, unavailable, incomplete

    static func inspect(_ o: Observation, lesson: String) -> ObservationGate {
        guard !o.title.isEmpty, !o.items.isEmpty else { return .unavailable }
        guard lesson == "profit" || lesson == "sort" else { return .ready }
        if UIQuery.named(["Accept", "接受"], in:o, role:"AXButton") != nil,
           UIQuery.named(["Cancel", "取消"], in:o, role:"AXButton") != nil {
            return .editing
        }
        let dialogIDs = lesson == "profit" ? ["maintitle", "ED_RANGE", "LB_SERIES", "charttype"] : ["cbHeader", "SortKeyFrame"]
        if dialogIDs.contains(where: { UIQuery.id($0, in:o) != nil }) { return .ready }
        let columns = lesson == "profit" ? ["A","B","C","D","E"] : ["A","B","C"]
        let cells = (1...6).flatMap { row in columns.map { "\($0)\(row)" } }
        return cells.allSatisfy { UIQuery.cell($0, in:o) != nil } ? .ready : .incomplete
    }

    var message: String {
        switch self {
        case .ready: return ""
        case .editing: return "正在输入，进度已保留。输入完成后按 Return 确认；按 Esc 可以取消这次输入。"
        case .unavailable: return "暂时没读到本次练习，进度已保留。切回练习窗口即可继续。"
        case .incomplete: return "暂时没读全表格，进度已保留。若正在编辑图表或打开弹窗，先按 Esc 返回表格；若滚走了，请回到左上角。"
        }
    }
}

struct GuidanceCheckpoint: Codable {
    var number: Int
    var title: String
    var instruction: String
    var why: String
    init(_ g: Guidance) { number=g.number; title=g.title; instruction=g.instruction; why=g.why }
    var guidance: Guidance { .init(number:number,title:title,instruction:instruction,why:why,target:nil,evidence:"正在重新连接；保留上次操作进度，尚未重新核对。") }
}

struct GuidanceSession {
    var last: Guidance?
    private var pendingStep: Int?
    private var pendingTimestamp: Date?

    mutating func hold(_ gate: ObservationGate) -> Guidance {
        pendingStep=nil; pendingTimestamp=nil
        var g=last ?? Guidance(number:1,title:"等待练习画面",instruction:"请先完成当前输入，或切回本次练习。",why:"",target:nil,evidence:"")
        g.target=nil // Old screen coordinates are never reused during an uncertain read.
        g.evidence=gate.message
        return g
    }

    mutating func resolve(_ candidate: Guidance, timestamp: Date) -> (guidance: Guidance, accepted: Bool) {
        var next=candidate
        if let last, candidate.number < last.number {
            // Require a second independent observation before undoing progress.
            guard pendingStep == candidate.number, let previous=pendingTimestamp, timestamp > previous else {
                pendingStep=candidate.number; pendingTimestamp=timestamp
                var held=last; held.target=nil
                held.evidence="画面有变化，正在重新确认；暂时保留当前步骤。"
                return (held,false)
            }
            next.evidence="已再次确认当前表格，需要回到第 \(candidate.number) 步。"+candidate.evidence
        }
        pendingStep=nil; pendingTimestamp=nil; last=next
        return (next,true)
    }
}
