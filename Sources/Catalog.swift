import Foundation

struct LessonDefinition:Identifiable {
    let id:String
    let title:String
    let summary:String
    let bundleID:String
    let appPath:String
    let resource:String
    let fileExtension:String
    let total:Int
    let dialogs:[String]
    var watchedTexts:[String] = []
    var tutorial:TutorialPack? = nil
}

enum LessonCatalog {
    private static let builtInLessons:[LessonDefinition]=[
        .init(id:"sort",title:"入门 · 整行排序",summary:"选区、排序和保存，保留人员与金额的对应关系。",bundleID:"org.libreoffice.script",appPath:"/Applications/LibreOffice.app",resource:"销售排序练习",fileExtension:"fods",total:7,dialogs:["Sort","排序"]),
        .init(id:"profit",title:"进阶 · 利润分析与图表",summary:"计算利润和利润率，向下填充公式，设置百分比，汇总并制作比较图。",bundleID:"org.libreoffice.script",appPath:"/Applications/LibreOffice.app",resource:"利润分析练习",fileExtension:"fods",total:16,dialogs:["Chart Wizard","图表向导","Chart Type","图表类型"]),
        .init(id:"text",title:"跨软件 · 简报排版",summary:"在 macOS 文本编辑里，设置标题字号与粗体，把正文变成原生圆点列表。",bundleID:"com.apple.TextEdit",appPath:"/System/Applications/TextEdit.app",resource:"简报排版练习",fileExtension:"rtf",total:8,dialogs:[],watchedTexts:TextVerifier.watched)
    ]
    static private(set) var lessons:[LessonDefinition] = builtInLessons + TutorialLibrary.load().map(\.definition)
    static func reload() {
        lessons = builtInLessons + TutorialLibrary.load().map(\.definition)
    }
    static func definition(_ id:String)->LessonDefinition {lessons.first{$0.id == id} ?? lessons[0]}
}

enum UIQuery {
    static func id(_ id:String,in observation:Observation,role:String?=nil)->UIItem? {
        observation.items.first{$0.identifier == id && (role == nil || $0.role == role)}
    }
    static func named(_ names:[String],in observation:Observation,role:String?=nil)->UIItem? {
        observation.items.first{(names.contains($0.title) || names.contains($0.detail.components(separatedBy:" · ").first ?? "")) && (role == nil || $0.role == role)}
    }
    static func cell(_ address:String,in observation:Observation)->UIItem? {SortingLesson.cell(address,in:observation.items)}
    static func range(_ addresses:[String],in observation:Observation)->UIItem? {
        let cells=addresses.compactMap{cell($0,in:observation)}
        guard cells.count==addresses.count,let first=cells.first else{return nil}
        var merged=first
        merged.id="range-"+addresses.joined(separator:",")
        merged.title=addresses.first!+":"+addresses.last!
        merged.rect=cells.reduce(CGRect.null){$0.union($1.rect)}
        return merged
    }
    static func selected(_ addresses:[String],in observation:Observation)->Bool {
        let selected=Set(observation.items.filter{($0.role=="AXTextField" || $0.role=="AXCell") && $0.selected}.compactMap{item in addresses.contains(item.title) || item.title.range(of:"^[A-Z]+[0-9]+$",options:.regularExpression) != nil ? item.title:nil})
        guard selected==Set(addresses),!addresses.isEmpty else{return false}
        if let box=id("pos_window",in:observation) {
            let actual=(box.value.isEmpty ? box.title:box.value).replacingOccurrences(of:"$",with:"")
            let expected=addresses.first!+":"+addresses.last!
            if actual.range(of:"^[A-Z]+[0-9]+(:[A-Z]+[0-9]+)?$",options:.regularExpression) != nil && actual != expected{return false}
        }
        return true
    }
    static func currentAddress(in o:Observation)->String {
        guard let box=id("pos_window",in:o) else{return "未识别"}
        return box.value.isEmpty ? box.title:box.value
    }
    static func selectionEvidence(_ addresses:[String],in o:Observation)->String {
        let count=addresses.filter{cell($0,in:o)?.selected == true}.count
        let range=(addresses.first ?? "")+":"+(addresses.last ?? "")
        let current=currentAddress(in:o)
        if !current.contains(":") {return "当前停在 \(current) 一个格子；需要选中 \(range) 共 \(addresses.count) 格。"}
        return "当前：\(current)；目标：\(range)。已确认目标中的 \(count)/\(addresses.count) 格被选中。"
    }
    static func numeric(_ text:String)->Double? {
        let cleaned=text.replacingOccurrences(of:",",with:"").replacingOccurrences(of:"%",with:"").trimmingCharacters(in:.whitespacesAndNewlines)
        guard let n=Double(cleaned) else{return nil}
        return text.contains("%") ? n/100:n
    }
    static func matchesDisplayed(_ text:String, expected:Double)->Bool {
        guard let value=numeric(text) else{return false}
        // Percent formatting rounds only the display; final verification still
        // checks the exact saved numeric value and formula independently.
        guard text.contains("%") else{return abs(value-expected)<0.00001}
        let number=text.replacingOccurrences(of:"%",with:"").trimmingCharacters(in:.whitespacesAndNewlines)
        let decimals=number.split(separator:".",omittingEmptySubsequences:false).dropFirst().first?.count ?? 0
        return abs(value-expected) <= 0.5 * pow(10.0,-Double(decimals)) / 100 + 1e-10
    }
}
