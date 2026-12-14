import Foundation

struct Guidance {
    var number: Int
    var title: String
    var instruction: String
    var why: String
    var target: UIItem?
    var evidence: String
}

enum SortingLesson {
    static func cell(_ address:String, in items:[UIItem])->UIItem? {
        items.first { ($0.role == "AXTextField" || $0.role == "AXCell") && ($0.title == address || $0.detail == address) }
    }
    static func guide(_ observation:Observation, saved:Bool,selectionConfirmed:Bool=false)->Guidance {
        let items=observation.items
        func find(_ name:String)->UIItem? { items.first { $0.title == name || $0.detail == name } }
        func identifier(_ id:String, role:String?=nil)->UIItem? { items.first { $0.identifier == id && (role == nil || $0.role == role!) } }
        let values=(1...6).map { r in ["A","B","C"].map { cell("\($0)\(r)",in:items)?.value ?? "" } }
        if saved {
            return .init(number:7,title:"这张表，排好了",instruction:"销售额已经从高到低排列。姓名、地区和金额仍然对应，文件也已保存。",why:"你学会的是按某一列排序，同时保持整行数据一起移动。",target:cell("C2",in:items),evidence:"已核对真实文件的 6 行 × 3 列")
        }
        let header=identifier("cbHeader")
        let column=identifier("sortlb",role:"AXTextArea") ?? items.first{$0.identifier == "sortlb" && $0.value == "Sales"}
        if (header != nil || identifier("SortKeyFrame") != nil) && !selectionConfirmed {
            return .init(number:1,title:"先回到练习表格",instruction:"点击 Cancel（取消）关掉这个排序窗口。我们从选择整张表开始。",why:"还没有确认你选中了这次练习的数据，不能直接开始排序。",target:identifier("cancel"),evidence:"尚未完成第一步，不会跳步")
        }
        if header != nil || identifier("SortKeyFrame") != nil {
            if let option=items.first(where:{$0.title == "Sales" && $0.role != "AXTextField" && $0.rect.width>0}) {
                return .init(number:3,title:"点选 Sales（销售额）",instruction:"在展开的列表中点击绿色框里的 Sales。",why:"这是金额所在的第三列。",target:option,evidence:"已识别下拉菜单中的真实选项")
            }
            if header?.value != "1" {
                return .init(number:3,title:"保留第一行表头",instruction:"勾选 Range contains column labels（范围包含列标签）。",why:"Name、Region、Sales 是标题，不应该和人员数据一起排序。",target:header,evidence:"已识别真实排序窗口；表头选项尚未勾选")
            }
            if column?.value != "Sales" {
                return .init(number:3,title:"按“销售额”来排",instruction:"打开 Sort Key 1 下面的 Column 下拉框，选择 Sales（销售额）。",why:"排序依据决定谁排在前面。这里比较的是金额。",target:identifier("sortlb",role:"AXPopUpButton") ?? column,evidence:"已识别排序设置；当前依据：\(column?.value ?? "待选择")")
            }
            let descending=items.filter{$0.identifier == "down" && $0.role == "AXRadioButton"}.sorted{$0.rect.minY<$1.rect.minY}.first
            if descending?.value != "1" {
                return .init(number:4,title:"让最大的金额在前面",instruction:"点击第一组 Descending（降序）。",why:"降序就是从大到小：3200 应该排在 2800 前面。",target:descending,evidence:"排序依据已经是“销售额”")
            }
            return .init(number:5,title:"应用这次排序",instruction:"点击 OK（确定）。其余排序条件保持原样。",why:"整行一起移动，姓名与金额才不会对不上。",target:identifier("ok"),evidence:"已识别：销售额 + 降序 + 保留表头")
        }
        if values == SheetVerifier.expected {
            return .init(number:6,title:"保存，再检查一次",instruction:"回到表格按 ⌘S 保存，然后点击这里的“检查结果”。",why:"画面排对了还不够，也要确认文件真正保存下来。",target:find("Save"),evidence:"画面中的行顺序正确，等待核对保存文件")
        }
        let selected=(1...6).flatMap{ r in ["A","B","C"].compactMap{cell("\($0)\(r)",in:items)} }.filter{$0.selected}.count
        let range=identifier("pos_window")
        if selected == 18 {
            return .init(number:2,title:"打开排序设置",instruction:"点击绿色框里的 Sort（排序）按钮。",why:"这里可以选择按哪一列、按什么顺序排列。",target:find("Sort") ?? find("排序"),evidence:"已确认 A1:C6 的 18 个单元格被选中")
        }
        return .init(number:1,title:"把整张小表选中",instruction:"先点左上角的 Name（姓名）单元格，再按一次 ⌘A，选中连续的数据区域。",why:"要把姓名、地区、金额一起选中，避免只移动金额，导致张冠李戴。",target:cell("A1",in:items) ?? range,evidence:"已选中 \(selected)/18 个练习单元格；完成后自动进入下一步")
    }
}
