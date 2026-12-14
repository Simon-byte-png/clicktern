import Foundation

enum ProfitLesson {
    static let profitRange=(2...5).map{"D\($0)"}
    static let marginRange=(2...5).map{"E\($0)"}
    static let chartRange=(1...5).flatMap{r in ["A","B","C","D"].map{"\($0)\(r)"}}
    static func guide(_ o:Observation,saved:Bool,snapshot:ProfitSnapshot,repair:LessonCheck?=nil)->Guidance {
        func field(_ id:String)->UIItem? {UIQuery.id(id,in:o)}
        func cell(_ address:String)->UIItem? {UIQuery.cell(address,in:o)}
        func value(_ address:String)->Double? {UIQuery.numeric(cell(address)?.value ?? "")}
        func range(_ addresses:[String])->UIItem? {UIQuery.range(addresses,in:o)}
        func step(_ n:Int,_ title:String,_ instruction:String,_ why:String,_ target:UIItem?,_ evidence:String)->Guidance {.init(number:n,title:title,instruction:instruction,why:why,target:target,evidence:evidence)}
        if saved{return step(16,"分析表和图表都完成了","你已完成公式、批量填充、格式、汇总和图表。","这些操作可以一起用于日常经营和工作数据分析。",cell("D6"),"已核对保存文件中的公式、格式及图表来源")}
        if let repair,!repair.success,let number=repair.repairStep {
            let target=number<=3 ? range(profitRange):number<=7 ? range(marginRange):number==8 ? cell("D6"):UIQuery.named(["Chart","图表"],in:o)
            return step(number,"检查发现一处需要修正",repair.message,"修正后按 ⌘S，再点“检查结果”。",target,"这是保存文件的检查结果，不是点击次数")
        }
        if let titleField=field("maintitle") {
            if titleField.value != ProfitVerifier.title{return step(13,"给图表写一个清楚的标题","在 Title 输入：Revenue, cost and profit","读者打开图表时，应该知道比较的是什么。",titleField,"已进入 Chart Elements（图表元素）")}
            if field("primaryYaxis")?.value != "CNY" {return step(13,"标明金额单位","在 Y axis 输入：CNY","这告诉读者，纵轴上的金额单位是人民币。",field("primaryYaxis"),"图表标题已经正确")}
            return step(14,"完成图表向导","点击 Finish（完成）。","图表会保留与表格数据的关联。",field("finish"),"标题与 CNY 单位已核对")
        }
        if field("ED_RANGE") != nil {
            let dataRange=(field("ED_RANGE")?.value ?? "").replacingOccurrences(of:"$",with:"")
            if dataRange != "Analysis.A1:D5" && dataRange != "Analysis.A1:Analysis.D5" {return step(11,"修正图表的数据范围","把 Data range 设置为 $Analysis.$A$1:$D$5。","Total 汇总行和 Margin 百分比不能混进这张金额比较图。",field("ED_RANGE"),"当前范围：\(field("ED_RANGE")?.value ?? "未识别")")}
            for (id,label) in [("RB_DATACOLS","Data series in columns"),("CB_FIRST_ROW_ASLABELS","First row as label"),("CB_FIRST_COLUMN_ASLABELS","First column as label")] {
                if field(id)?.value != "1" {return step(11,"让图表正确理解表头","选择 \(label)。","三列数字是三组数据，第一列是产品名。",field(id),"数据范围 A1:D5 已正确")}
            }
            return step(11,"范围和标签都正确","点击 Next >（下一步）。","保留按列组织数据、首行与首列作为标签。",field("next"),"已读到 A1:D5，以及三个正确的选项")
        }
        if field("LB_SERIES") != nil {return step(12,"确认三组比较数据","这里应有 Revenue、Cost、Profit，点击 Next >。","收入、成本、利润会用三种颜色区分。",field("next"),"已进入真实的数据系列页")}
        if field("charttype") != nil {
            let column=UIQuery.named(["Column","柱形图"],in:o)
            if column?.selected != true {return step(10,"选择柱状图","在左侧选择 Column（柱形图）。","并排的柱子适合比较每个产品的收入、成本与利润。",column,"已打开真实图表向导")}
            if field("3dlook")?.value == "1" {return step(10,"使用清楚的二维图表","取消勾选 3D Look。","二维图表更容易准确比较柱子的高度。",field("3dlook"),"Column 已选中")}
            return step(10,"保留普通柱状图","点击 Next >（下一步）。","下一页会检查实际数据来源。",field("next"),"已确认 Column，且未启用 3D")
        }
        let profits=zip(profitRange,ProfitVerifier.profit).allSatisfy{address,expected in abs((value(address) ?? -10000)-expected)<0.00001}
        let margins=zip(marginRange,ProfitVerifier.margin).allSatisfy{address,expected in UIQuery.matchesDisplayed(cell(address)?.value ?? "",expected:expected)}
        if value("D2") != 1100 {return step(1,"先算第一项利润","点击 D2，输入 =B2-C2，再按 Return。","利润 = 收入 − 成本。这里会算出 1100。",cell("D2"),"先在真实单元格里完成第一条公式")}
        if !profits {
            if !UIQuery.selected(profitRange,in:o){return step(2,"选中需要填充的四格","先单击 D2，再按住 Shift 单击 D5。四格应一起变色；选不中可点“换一种方法”或“帮我完成”。","第一格已经有公式，其余三格会沿用同样的计算关系。",range(profitRange),UIQuery.selectionEvidence(profitRange,in:o))}
            return step(3,"把公式向下填充","按 ⌘D，填充 D2:D5。","每一行的公式会自动使用本行的收入和成本。",range(profitRange),"已确认 D2:D5 都被选中")
        }
        if !UIQuery.matchesDisplayed(cell("E2")?.value ?? "",expected:ProfitVerifier.margin[0]){return step(4,"计算第一项利润率","点击 E2，输入 =D2/B2，再按 Return。","利润率表示收入中有多少比例成为利润。",cell("E2"),"四项利润：1100、1200、500、900")}
        if !margins {
            if !UIQuery.selected(marginRange,in:o){return step(5,"选中四项利润率","从 E2 选到 E5。也可点 E2，按住 Shift 连按三次 ↓。","接下来复用刚才的向下填充操作。",range(marginRange),UIQuery.selectionEvidence(marginRange,in:o))}
            return step(6,"批量算出利润率","按 ⌘D，填充 E2:E5。","不需要给每一行重复手写公式。",range(marginRange),"已确认 E2:E5 都被选中")
        }
        let percentages=marginRange.allSatisfy{cell($0)?.value.contains("%") == true}
        if !percentages {
            if !UIQuery.selected(marginRange,in:o){return step(7,"选中要显示为百分比的四格","选中 E2:E5。","格式变化不应改变计算值。",range(marginRange),"四个利润率已经计算正确")}
            return step(7,"把小数显示成百分比","点击工具栏的 %（Percent）按钮。","0.5 会显示为 50%，更容易阅读。",UIQuery.named(["Percent","百分比"],in:o),"选区已确认，等待百分比格式")
        }
        if value("D6") != 3700 {return step(8,"汇总全部利润","点击 D6，输入 =SUM(D2:D5)，按 Return。","SUM 会把四个产品的利润加起来，结果应是 3700。",cell("D6"),"四个利润率已显示为百分比")}
        let chartVisible=o.items.contains{$0.title == ProfitVerifier.title || $0.value == ProfitVerifier.title}
        if chartVisible || snapshot.chartCount>0 {return step(15,"保存并检查整份分析","按 ⌘S 保存，再点“检查结果”。","最终会检查公式本身、百分比格式、图表标题和数据来源。",UIQuery.named(["Save","保存"],in:o),"图表已创建；等待核对保存文件")}
        if !UIQuery.selected(chartRange,in:o){return step(9,"选择图表数据 A1:D5","从 A1 选到 D5，包含表头和四个产品。","先不选总计行和利润率列，三组金额才能公平比较。",range(chartRange),"利润汇总为 3700，准备生成图表")}
        return step(9,"插入比较图表","点击工具栏的 Chart（图表）按钮。","这次练习会走完图表向导的四页设置。",UIQuery.named(["Chart","图表"],in:o,role:"AXButton"),"已确认 A1:D5 的 20 个单元格")
    }
}
