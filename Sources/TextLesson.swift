import AppKit

struct TextSnapshot {
    var exists=false
    var contentCorrect=false
    var titleBold=false
    var titleSize=false
    var bodyLists=false
    var titleCorrect:Bool {contentCorrect && titleBold && titleSize}
}

enum TextVerifier {
    static let title="Weekly Brief"
    static let lines=["Review sales","Update forecast","Share next steps"]
    static let watched=[title]+lines
    static func read(_ url:URL)->TextSnapshot {
        guard let rich=try? NSAttributedString(url:url,options:[.documentType:NSAttributedString.DocumentType.rtf],documentAttributes:nil) else{return TextSnapshot()}
        var out=TextSnapshot();out.exists=true
        let plain=rich.string as NSString
        let actual=rich.string.components(separatedBy:.newlines).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty}
        out.contentCorrect=actual == watched
        let heading=plain.range(of:title)
        if heading.location != NSNotFound {
            var bold=true,size=true
            rich.enumerateAttribute(.font,in:heading){font,_,_ in
                guard let f=font as? NSFont else{bold=false;size=false;return}
                bold = bold && NSFontManager.shared.traits(of:f).contains(.boldFontMask)
                size = size && abs(f.pointSize-24)<0.1
            }
            out.titleBold=bold;out.titleSize=size
        }
        out.bodyLists=lines.allSatisfy { line in
            let range=plain.range(of:line)
            guard range.location != NSNotFound else{return false}
            let p=rich.attribute(.paragraphStyle,at:range.location,effectiveRange:nil) as? NSParagraphStyle
            return p?.textLists.last?.markerFormat.rawValue == "{disc}"
        }
        return out
    }
    static func check(_ s:TextSnapshot)->LessonCheck {
        if !s.exists{return .init(success:false,message:"请先按 ⌘S 保存这份排版练习。",repairStep:7)}
        if !s.contentCorrect{return .init(success:false,message:"正文被改动了。请保留 Weekly Brief 和原来的三行内容，再保存。",repairStep:1)}
        if !s.titleBold{return .init(success:false,message:"标题还没有保存为粗体。只选标题，点 B，再按 ⌘S。",repairStep:2)}
        if !s.titleSize{return .init(success:false,message:"标题的实际字号还不是 24。选标题，在字号框输入 24 并回车，再保存。",repairStep:3)}
        if !s.bodyLists{return .init(success:false,message:"三行正文还不是原生圆点列表。选中正文，在“列表样式”里选 •，再保存。",repairStep:6)}
        return .init(success:true,message:"已核对：原文完整、标题实际为 24 号粗体、三行正文都是原生圆点列表。",repairStep:nil)
    }
}

enum TextLesson {
    static func guide(_ o:Observation,saved:Bool,snapshot:TextSnapshot,repair:LessonCheck?=nil)->Guidance {
        func named(_ names:[String],role:String?=nil)->UIItem?{UIQuery.named(names,in:o,role:role)}
        let heading=o.items.first{$0.role=="AXTextRange" && $0.title==TextVerifier.title}
        let bodyParts=o.items.filter{$0.role=="AXTextRange" && TextVerifier.lines.contains($0.title)}
        var body=bodyParts.first
        if bodyParts.count==3 {body?.rect=bodyParts.reduce(CGRect.null){$0.union($1.rect)}}
        let field=UIQuery.id("First Text View",in:o)
        let bold=named(["粗体","Bold"],role:"AXCheckBox")
        let size=named(["字体大小","Font size","Font Size"],role:"AXComboBox")
        let list=named(["列表样式","List styles","List Styles"])
        func step(_ n:Int,_ title:String,_ instruction:String,_ target:UIItem?,_ evidence:String)->Guidance{.init(number:n,title:title,instruction:instruction,why:"所有操作都在真正的“文本编辑”中完成。",target:target,evidence:evidence)}
        if saved{return step(8,"第二款软件也练习完成了","标题和列表都已保存，内容保持完整。",heading,"已读取 RTF 文稿的真实字体和列表格式")}
        if let repair,!repair.success,let n=repair.repairStep{return step(n,"这一处还需要修正",repair.message,n<=3 ? heading:body,"修正后保存，再点“检查结果”")}
        if !snapshot.titleCorrect {
            if o.selectedText.trimmingCharacters(in:.whitespacesAndNewlines) != TextVerifier.title {
                return step(1,"选中标题这一行","拖动选中 Weekly Brief。只选标题，不要连下面的正文一起选。",heading ?? field,"先确认实际文字选区，再设置格式")
            }
            if bold?.value != "1" {return step(2,"让标题加粗","点击工具栏的 B（粗体）。",bold,"已确认只选中了 Weekly Brief")}
            if size?.value != "24" {return step(3,"把标题改成 24 号","点击字号框，选中里面的数字，输入 24，再按 Return。",size,"标题已加粗；这里改变实际字号")}
            return step(4,"保存标题的排版","按 ⌘S。助手会检查文稿中的真实字号，保存后继续。",heading,"工具栏显示 24；等待保存文件确认")
        }
        if snapshot.bodyLists || field?.value.contains("•") == true {return step(7,"保存并检查排版结果","按 ⌘S，再点助手里的“检查结果”。",body,"标题已保存为 24 号粗体；已发现列表格式")}
        if !TextVerifier.lines.allSatisfy({o.selectedText.contains($0)}) || o.selectedText.contains(TextVerifier.title) {
            return step(5,"选中下面的三行正文","从 Review sales 选到 Share next steps，别选到标题。",body ?? field,"标题已通过保存文件检查")
        }
        if let bullet=named(["•"],role:"AXMenuItem") {return step(6,"选择圆点列表","点击菜单里的 •。不要手动给每一行输入圆点。",bullet,"三行正文已选中，列表菜单已打开")}
        return step(6,"把三行正文做成列表","点击工具栏的“列表样式”，再选 • 圆点。",list,"已确认三行正文选区，不包含标题")
    }
}
