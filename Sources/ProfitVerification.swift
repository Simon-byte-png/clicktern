import Foundation

struct SheetCell {
    var text=""
    var value:Double?
    var formula=""
    var style=""
}
struct ProfitSnapshot {
    var cells:[String:SheetCell]=[:]
    var percentageCells=Set<String>()
    var chartTitle=""
    var chartClass=""
    var chartRanges:[String]=[]
    var categories=""
    var axisTitle=""
    var chartCount=0
    var exists=false
}
struct LessonCheck {
    var success:Bool
    var message:String
    var repairStep:Int?
}

enum ProfitVerifier {
    static let title="Revenue, cost and profit"
    static let products=["Coffee","Tea","Cake","Juice"]
    static let revenue=[3200.0,2800,2200,1800]
    static let cost=[2100.0,1600,1700,900]
    static let profit=[1100.0,1200,500,900]
    static var margin:[Double]{zip(profit,revenue).map{$0/$1}}
    static func attribute(_ element:XMLElement,_ name:String)->String {element.attribute(forName:name)?.stringValue ?? ""}
    static func query(_ node:XMLNode,_ path:String)->[XMLElement] {(try? node.nodes(forXPath:path))?.compactMap{$0 as? XMLElement} ?? []}
    static func formula(_ input:String)->String {
        input.uppercased().replacingOccurrences(of:"OF:=",with:"").replacingOccurrences(of:"=",with:"").replacingOccurrences(of:"[",with:"").replacingOccurrences(of:"]",with:"").replacingOccurrences(of:".",with:"").replacingOccurrences(of:"$",with:"").replacingOccurrences(of:" ",with:"")
    }
    static func read(_ url:URL)->ProfitSnapshot {
        var out=ProfitSnapshot()
        guard let doc=try? XMLDocument(contentsOf:url,options:[]),let sheet=query(doc,"//office:spreadsheet/table:table[@table:name='Analysis']").first else{return out}
        out.exists=true
        let styles=query(doc,"//style:style[@style:family='table-cell']")
        let percentages=Set(query(doc,"//number:percentage-style").map{attribute($0,"style:name")})
        let percentageStyles=Set(styles.filter{percentages.contains(attribute($0,"style:data-style-name"))}.map{attribute($0,"style:name")})
        var columnStyles:[String]=[]
        for column in query(sheet,"./table:table-column | ./table:table-columns/table:table-column") {
            columnStyles += Array(repeating:attribute(column,"table:default-cell-style-name"),count:min(Int(attribute(column,"table:number-columns-repeated")) ?? 1,16))
        }
        var rowIndex=1
        for row in query(sheet,"./table:table-row | ./table:table-header-rows/table:table-row") {
            guard rowIndex<=20 else{break}
            var col=0
            for cell in row.children?.compactMap({$0 as? XMLElement}) ?? [] where cell.name == "table:table-cell" || cell.name == "table:covered-table-cell" {
                let repeatCount=min(Int(attribute(cell,"table:number-columns-repeated")) ?? 1,16)
                for _ in 0..<repeatCount where col<12 {
                    let address=String(UnicodeScalar(65+col)!)+String(rowIndex)
                    let text=cell.elements(forName:"text:p").map{$0.stringValue ?? ""}.joined(separator:"\n")
                    let explicitStyle=attribute(cell,"table:style-name")
                    let rowStyle=attribute(row,"table:default-cell-style-name")
                    let style = !explicitStyle.isEmpty ? explicitStyle : !rowStyle.isEmpty ? rowStyle : col<columnStyles.count ? columnStyles[col] : ""
                    out.cells[address]=SheetCell(text:text,value:Double(attribute(cell,"office:value")),formula:attribute(cell,"table:formula"),style:style)
                    if percentageStyles.contains(style){out.percentageCells.insert(address)}
                    col += 1
                }
                if col>=12{break}
            }
            rowIndex += min(Int(attribute(row,"table:number-rows-repeated")) ?? 1,20)
        }
        let charts=query(sheet,".//chart:chart")
        out.chartCount=charts.count
        if let chart=charts.first {
            out.chartClass=attribute(chart,"chart:class")
            out.chartTitle=query(chart,"./chart:title/text:p").map{$0.stringValue ?? ""}.joined()
            out.chartRanges=query(chart,"./chart:plot-area/chart:series").map{attribute($0,"chart:values-cell-range-address")}
            out.categories=query(chart,".//chart:categories").first.map{attribute($0,"table:cell-range-address")} ?? ""
            out.axisTitle=query(chart,".//chart:axis[@chart:dimension='y']/chart:title/text:p").map{$0.stringValue ?? ""}.joined().trimmingCharacters(in:.whitespacesAndNewlines)
        }
        return out
    }
    static func check(_ snapshot:ProfitSnapshot)->LessonCheck {
        guard snapshot.exists else{return .init(success:false,message:"还没有读到保存的分析表，请按 ⌘S 保存。",repairStep:15)}
        for i in 0..<4 {
            let r=i+2
            guard snapshot.cells["A\(r)"]?.text == products[i],snapshot.cells["B\(r)"]?.value == revenue[i],snapshot.cells["C\(r)"]?.value == cost[i] else{return .init(success:false,message:"原始数据被改动了，请先恢复 Product、Revenue、Cost 三列。",repairStep:1)}
            let d=snapshot.cells["D\(r)"]
            guard formula(d?.formula ?? "") == "B\(r)-C\(r)",d?.value == profit[i] else{return .init(success:false,message:"D\(r) 还不是正确的利润公式。请输入 =B\(r)-C\(r)，保存后再检查；只手填结果不算完成。",repairStep:i==0 ? 1:2)}
            let e=snapshot.cells["E\(r)"]
            guard formula(e?.formula ?? "") == "D\(r)/B\(r)",abs((e?.value ?? -100)-margin[i])<0.000001 else{return .init(success:false,message:"E\(r) 的利润率公式不正确，应为 =D\(r)/B\(r)。请保存后再检查。",repairStep:i==0 ? 4:5)}
            guard snapshot.percentageCells.contains("E\(r)") else{return .init(success:false,message:"E\(r) 还没有保存为百分比格式。选中 E2:E5，点击百分比，再保存。",repairStep:7)}
        }
        guard formula(snapshot.cells["D6"]?.formula ?? "") == "SUM(D2:D5)",snapshot.cells["D6"]?.value == 3700 else{return .init(success:false,message:"汇总必须使用 =SUM(D2:D5)，并得到 3700。请保存后再检查。",repairStep:8)}
        guard snapshot.chartCount==1 else{return .init(success:false,message:"需要一张比较图，目前保存文件里有 \(snapshot.chartCount) 张。",repairStep:9)}
        guard snapshot.chartTitle==title,snapshot.chartClass=="chart:bar",snapshot.axisTitle=="CNY" else{return .init(success:false,message:"请核对图表类型、标题和纵轴 CNY，并保存后再检查。",repairStep:13)}
        let expected=["Analysis.B2:Analysis.B5","Analysis.C2:Analysis.C5","Analysis.D2:Analysis.D5"]
        guard snapshot.chartRanges==expected,snapshot.categories=="Analysis.A2:Analysis.A5" else{return .init(success:false,message:"图表数据来源不对，应为 A1:D5 的三组数值；不能把 Total 或 Margin 混入。",repairStep:10)}
        return .init(success:true,message:"已核对：8 个逐行公式、3700 的汇总、4 个百分比格式，以及图表的标题、单位和三个数据来源。",repairStep:nil)
    }
}
