import Foundation

struct VerificationResult {
    var success: Bool
    var message: String
    var rows: [[String]]
}

final class FlatSheetParser: NSObject, XMLParserDelegate {
    var rows:[[String]]=[]
    private var row:[String]=[]
    private var cell=""
    private var numeric=""
    private var inParagraph=false
    private var inCell=false
    private var repeatCell=1
    private var repeatRow=1
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        if name=="table:table-row"{row=[];repeatRow=min(Int(attributes["table:number-rows-repeated"] ?? "1") ?? 1,12)}
        if name=="table:table-cell"{cell="";numeric=attributes["office:value"] ?? "";inCell=true;repeatCell=min(Int(attributes["table:number-columns-repeated"] ?? "1") ?? 1,8)}
        if name=="text:p" && inCell{inParagraph=true}
    }
    func parser(_ parser:XMLParser,foundCharacters string:String){if inParagraph{cell+=string}}
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
        if name=="text:p"{inParagraph=false}
        if name=="table:table-cell"{for _ in 0..<repeatCell{row.append(numeric.isEmpty ? cell:numeric)};inCell=false}
        if name=="table:table-row" && rows.count<20{for _ in 0..<repeatRow where rows.count<20{rows.append(row)}}
    }
    static func read(_ url:URL)->[[String]]? {
        guard let data=try? Data(contentsOf:url) else{return nil}
        let parser=XMLParser(data:data),delegate=FlatSheetParser()
        parser.delegate=delegate
        guard parser.parse() else{return nil}
        return delegate.rows
    }
}

enum SheetVerifier {
    static let expected:[[String]]=[
        ["Name","Region","Sales"],
        ["陈雯","宁波","3200"],
        ["李明","上海","2800"],
        ["周宁","苏州","2200"],
        ["王敏","杭州","1800"],
        ["赵强","杭州","1500"]
    ]
    static func verify(_ url:URL)->VerificationResult {
        guard let raw=FlatSheetParser.read(url) else{return .init(success:false,message:"还无法读取保存后的练习文件。",rows:[])}
        let rows=raw.prefix(6).map{Array($0.prefix(3))}
        if rows==expected{return .init(success:true,message:"已核对保存文件：销售额从高到低排列，姓名与地区仍一一对应，表头完整。",rows:rows)}
        if rows.first != expected.first{return .init(success:false,message:"表头的位置变了。请撤销这次排序，确保排序保留第一行表头。",rows:rows)}
        let old=rows.dropFirst().map{$0.joined(separator:"|")}.sorted()
        let correct=expected.dropFirst().map{$0.joined(separator:"|")}.sorted()
        if old != correct{return .init(success:false,message:"姓名、地区与金额的对应关系不完整。可能只排序了一列，请撤销后选择整个 A1:C6 区域。",rows:rows)}
        return .init(success:false,message:"保存文件中的顺序还不对。确认按销售额降序排列，并按 ⌘S 保存后再检查。",rows:rows)
    }
}
