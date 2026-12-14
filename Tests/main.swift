import Foundation
import AppKit

var failures=0
func check(_ condition:Bool,_ name:String){print("\(condition ? "PASS":"FAIL") \(name)");if !condition{failures += 1}}
let root=URL(fileURLWithPath:CommandLine.arguments[1])
let fixture=root.appendingPathComponent("fixtures/销售排序练习.fods")
let rows=FlatSheetParser.read(fixture) ?? []
check(rows.count == 6 && rows[1] == ["王敏","杭州","1800"],"read original worksheet")
check(!SheetVerifier.verify(fixture).success,"unsorted file cannot pass")
let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
func write(_ rows:[[String]],_ name:String)throws->URL {
    let content=rows.map { row in "<table:table-row>"+row.map{"<table:table-cell><text:p>\($0)</text:p></table:table-cell>"}.joined()+"</table:table-row>" }.joined()
    let xml="<office:document xmlns:office='urn:oasis:names:tc:opendocument:xmlns:office:1.0' xmlns:table='urn:oasis:names:tc:opendocument:xmlns:table:1.0' xmlns:text='urn:oasis:names:tc:opendocument:xmlns:text:1.0'>\(content)</office:document>"
    let url=dir.appendingPathComponent(name);try xml.write(to:url,atomically:true,encoding:.utf8);return url
}
let sorted=try write(SheetVerifier.expected,"sorted.fods")
check(SheetVerifier.verify(sorted).success,"correct full-row sort passes")
var mismatch=SheetVerifier.expected;mismatch[1][0]="王敏"
let bad=try write(mismatch,"bad.fods")
check(!SheetVerifier.verify(bad).success && SheetVerifier.verify(bad).message.contains("对应关系"),"column-only sort rejected")
var header=SheetVerifier.expected;header.swapAt(0,1)
check(SheetVerifier.verify(try write(header,"header.fods")).message.contains("表头"),"moved header rejected")
func item(_ title:String,_ value:String="",_ selected:Bool=false,_ role:String="AXTextField",_ id:String="")->UIItem {
    .init(id:UUID().uuidString,identifier:id,role:role,title:title,detail:"",value:value,rect:CGRect(x:100,y:100,width:50,height:20),enabled:true,selected:selected,source:"test")
}
var observation=Observation()
observation.items=[item("A1","姓名",true),item("A1:C6","",false,"AXComboBox","pos_window")]
check(SortingLesson.guide(observation,saved:false).number == 1,"typed range alone does not advance")
observation.items=(1...6).flatMap{r in ["A","B","C"].map{item("\($0)\(r)","",true)}}+[item("Sort","",false,"AXButton")]
check(SortingLesson.guide(observation,saved:false).number == 2,"18 actual selected cells advance")
observation.items=[item("Range contains column labels","0",false,"AXCheckBox","cbHeader")]
check(SortingLesson.guide(observation,saved:false,selectionConfirmed:true).title.contains("表头"),"unchecked header is corrected")
observation.items=[item("Range contains column labels","1",false,"AXCheckBox","cbHeader"),item("Column","Sales",false,"AXTextArea","sortlb"),item("Descending","0",false,"AXRadioButton","down")]
check(SortingLesson.guide(observation,saved:false,selectionConfirmed:true).target?.identifier == "down","guide to descending after column choice")
observation.items[2].value="1"
check(SortingLesson.guide(observation,saved:false,selectionConfirmed:true).title == "应用这次排序","ready settings advance")
check(SortingLesson.guide(observation,saved:false).number == 1,"stale dialog never skips first lesson step")
check(SortingLesson.guide(observation,saved:false,selectionConfirmed:true).number == 5,"descending selection advances counter to next step")
let external=CGRect(x:-1920,y:0,width:1920,height:1080)
let dialog=CGRect(x:-1254,y:300,width:587,height:511)
let radio=CGRect(x:-780,y:660,width:90,height:22)
let bubble=BubbleLayout.place(target:radio,obstacle:dialog,screen:external,size:CGSize(width:300,height:170))
check(!bubble.intersects(dialog),"hint avoids entire sort dialog on external display")
check(external.contains(bubble),"hint stays on target display")
let moved=dialog.offsetBy(dx:-300,dy:120)
let movedTarget=radio.offsetBy(dx:-300,dy:120)
let movedBubble=BubbleLayout.place(target:movedTarget,obstacle:moved,screen:external,size:CGSize(width:300,height:170))
check(!movedBubble.intersects(moved),"moved dialog stays unobstructed")
let completed=ProfitVerifier.read(root.appendingPathComponent("Tests/fixtures/profit-completed.fods"))
check(ProfitVerifier.check(completed).success,"real saved formula and chart workflow passes")
check(completed.cells["D6"]?.value==3700,"repeated empty cells keep SUM at D6")
check(completed.cells["A2"]?.text=="Coffee" && completed.cells["D2"]?.value==1100,"embedded chart table cannot replace main cells")
var constant=completed;constant.cells["D2"]?.formula=""
check(!ProfitVerifier.check(constant).success,"typed constant cannot masquerade as a formula")
var wrongReference=completed;wrongReference.cells["E3"]?.formula="of:=[.D2]/[.B2]"
check(!ProfitVerifier.check(wrongReference).success,"wrong relative reference rejected despite cached value")
var wrongChart=completed;wrongChart.chartRanges[2]="Analysis.E2:Analysis.E5"
check(!ProfitVerifier.check(wrongChart).success,"chart with margin mixed into amounts rejected")
var noPercent=completed;noPercent.percentageCells.remove("E4")
check(ProfitVerifier.check(noPercent).repairStep==7,"missing percentage format returns actionable repair")
let blank=ProfitVerifier.read(root.appendingPathComponent("fixtures/利润分析练习.fods"))
check(!ProfitVerifier.check(blank).success,"fresh analysis fixture cannot pass")
var live=Observation();live.items=[item("D2","",false)]
check(ProfitLesson.guide(live,saved:false,snapshot:blank).number==1,"fresh profit lesson starts at first formula")
live.items=[item("D2","1100",true),item("D3","",false),item("D4","",false),item("D5","",false)]
check(ProfitLesson.guide(live,saved:false,snapshot:blank).number==2,"one formula does not falsely imply filled range")
for i in 0..<4 {live.items[i].selected=true}
check(ProfitLesson.guide(live,saved:false,snapshot:blank).number==3,"real selected four-cell range enables fill step")
let completedText=TextVerifier.read(root.appendingPathComponent("Tests/fixtures/text-completed.rtf"))
check(TextVerifier.check(completedText).success,"real TextEdit saved RTF passes font and list checks")
let blankText=TextVerifier.read(root.appendingPathComponent("fixtures/简报排版练习.rtf"))
check(blankText.contentCorrect && !TextVerifier.check(blankText).success,"plain report cannot pass formatting checks")
var wrongSize=completedText;wrongSize.titleSize=false
check(TextVerifier.check(wrongSize).repairStep==3,"wrong real font size routes back to size step")
var manualBullet=completedText;manualBullet.bodyLists=false
check(TextVerifier.check(manualBullet).repairStep==6,"visual bullet without native list metadata is rejected")
var textObservation=Observation();textObservation.items=[item("Weekly Brief","",false,"AXTextRange")]
check(TextLesson.guide(textObservation,saved:false,snapshot:blankText).number==1,"TextEdit starts from actual title selection")
textObservation.selectedText="Weekly Brief"
textObservation.items += [item("粗体","1",false,"AXCheckBox"),item("字体大小","24",false,"AXComboBox")]
check(TextLesson.guide(textObservation,saved:false,snapshot:blankText).number==4,"toolbar claims alone require saved font verification")
let smallDocument=CGRect(x:500,y:200,width:585,height:487)
let controller=BubbleLayout.place(target:smallDocument,obstacle:smallDocument,screen:CGRect(x:0,y:0,width:1920,height:1080),size:CGSize(width:344,height:580))
check(!controller.intersects(smallDocument),"controller sits outside small TextEdit document")
let formattedText=try NSMutableAttributedString(url:root.appendingPathComponent("Tests/fixtures/text-completed.rtf"),options:[.documentType:NSAttributedString.DocumentType.rtf],documentAttributes:nil)
let bodyRange=(formattedText.string as NSString).range(of:"Review sales")
formattedText.addAttribute(.paragraphStyle,value:NSParagraphStyle.default,range:bodyRange)
let withoutList=dir.appendingPathComponent("without-native-list.rtf")
try formattedText.data(from:NSRange(location:0,length:formattedText.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf]).write(to:withoutList)
check(!TextVerifier.check(TextVerifier.read(withoutList)).success,"actual RTF missing one list paragraph fails verification")
var onlyOneLine=Observation();onlyOneLine.selectedText="Review sales"
var titleDone=blankText;titleDone.titleBold=true;titleDone.titleSize=true
check(TextLesson.guide(onlyOneLine,saved:false,snapshot:titleDone).number==5,"one body line cannot pass three-line selection gate")
var exactSelection=Observation();exactSelection.title="practice.fods";exactSelection.activeTitle=exactSelection.title
exactSelection.items=(2...5).map{item("D\($0)","",true)}+[item("D2:D5","",false,"AXComboBox","pos_window")]
check(UIQuery.selected(ProfitLesson.profitRange,in:exactSelection),"exact four-cell selection accepted")
var overSelection=exactSelection;overSelection.items.append(item("D1","Profit",true))
check(!UIQuery.selected(ProfitLesson.profitRange,in:overSelection),"selection containing header cannot pass fill gate")
var wrongAddress=exactSelection;wrongAddress.items[4].title="D2:D50"
check(!UIQuery.selected(ProfitLesson.profitRange,in:wrongAddress),"oversized range rejected even if visible four cells selected")
var typedOnly=exactSelection;for i in 0..<4{typedOnly.items[i].selected=false}
check(!UIQuery.selected(ProfitLesson.profitRange,in:typedOnly),"typed address without actual selection cannot advance")
let rescueGuide=Guidance(number:2,title:"select",instruction:"",why:"",target:nil,evidence:"")
let rescuePlan=AssistancePlan.make(lesson:"profit",guidance:rescueGuide,observation:exactSelection)!
check(rescuePlan.allowed && rescuePlan.verified(in:exactSelection),"scoped selection plan validates actual result")
var injected=rescuePlan;injected.range="A1:Z999"
check(!injected.allowed,"arbitrary range cannot reach input executor")
var dialogObservation=exactSelection;dialogObservation.activeTitle="Chart Wizard"
check(AssistancePlan.make(lesson:"profit",guidance:rescueGuide,observation:dialogObservation)==nil,"unexpected dialog disables selection assistance")
var ledger=PracticeHistory();ledger.record(step:2,mode:"skipped",action:"select")
let restored=try JSONDecoder().decode(PracticeHistory.self,from:JSONEncoder().encode(ledger))
check(restored.summary.contains("跳过未练") && !restored.summary.contains("已完成"),"skip record survives persistence without claiming mastery")
check(RecoveryGuidance.preview(lesson:"profit",step:3).target==nil,"preview does not point at an unsafe dependent action")
let alternate=RecoveryGuidance.alternate(rescueGuide,lesson:"profit",in:typedOnly)
check(alternate.target?.identifier=="pos_window" && alternate.instruction.contains("D2:D5"),"alternate route anchors real address box")
var fullSheet=Observation();fullSheet.title="practice.fods";fullSheet.activeTitle=fullSheet.title
fullSheet.items=(1...6).flatMap{r in ["A","B","C","D","E"].map{item("\($0)\(r)")}}
check(ObservationGate.inspect(fullSheet,lesson:"profit")==(.ready),"present blank cells are readable, not missing")
var editingSheet=fullSheet;editingSheet.items=[item("Cell E2","",false,"AXGroup"),item("Accept","",false,"AXButton"),item("Cancel","",false,"AXButton"),item("","=",false,"AXTextArea")]
check(ObservationGate.inspect(editingSheet,lesson:"profit")==(.editing),"real Calc edit mode with no cells is classified as editing")
var partialSheet=fullSheet;partialSheet.items.removeAll{$0.title=="D2"}
check(ObservationGate.inspect(partialSheet,lesson:"profit")==(.incomplete),"missing D2 never means empty D2")
check(ObservationGate.inspect(Observation(),lesson:"profit")==(.unavailable),"switching away from practice cannot restart lesson")
var wizard=fullSheet;wizard.items=[item("Chart type","",false,"AXGroup","charttype")]
check(ObservationGate.inspect(wizard,lesson:"profit")==(.ready),"real chart wizard remains readable without grid")
var session=GuidanceSession()
let step4=Guidance(number:4,title:"计算第一项利润率",instruction:"E2 输入 =D2/B2",why:"利润率",target:item("E2"),evidence:"")
_ = session.resolve(step4,timestamp:Date(timeIntervalSince1970:1))
let held=session.hold(.editing)
check(held.number==4 && held.target==nil && held.instruction.contains("E2"),"slow formula entry keeps step 4 and removes stale rectangle")
check(session.hold(.unavailable).number==4 && session.hold(.incomplete).number==4,"missing observations preserve actual last step")
let firstStep=ProfitLesson.guide(fullSheet,saved:false,snapshot:blank)
check(!session.resolve(firstStep,timestamp:Date(timeIntervalSince1970:2)).accepted,"one transient blank frame cannot regress")
check(!session.resolve(firstStep,timestamp:Date(timeIntervalSince1970:2)).accepted,"same scan cannot confirm a regression twice")
check(session.resolve(firstStep,timestamp:Date(timeIntervalSince1970:3)).guidance.number==1,"actual cleared formula can regress after two independent reads")
let checkpoint=try JSONDecoder().decode(GuidanceCheckpoint.self,from:JSONEncoder().encode(GuidanceCheckpoint(step4)))
check(checkpoint.guidance.number==4 && checkpoint.guidance.target==nil,"restart restores progress without stale coordinates")
for (display,expected) in zip(["34.38%","42.86%","22.73%","50%"],ProfitVerifier.margin) {
    check(UIQuery.matchesDisplayed(display,expected:expected),"rounded display \(display) retains completed margin step")
}
check(!UIQuery.matchesDisplayed("35%",expected:ProfitVerifier.margin[0]),"wrong rounded percent still rejected")
check(!UIQuery.matchesDisplayed("0",expected:ProfitVerifier.margin[0]),"blank-like zero cannot masquerade as computed margin")
var formattedSheet=fullSheet
for i in 0..<4 {
    formattedSheet.items[formattedSheet.items.firstIndex{$0.title=="D\(i+2)"}!].value=String(ProfitVerifier.profit[i])
    formattedSheet.items[formattedSheet.items.firstIndex{$0.title=="E\(i+2)"}!].value=["34.38%","42.86%","22.73%","50% "][i]
}
check(ProfitLesson.guide(formattedSheet,saved:false,snapshot:blank).number==8,"percent format cannot send the learner back to step 4")

let pack=try JSONDecoder().decode(TutorialPack.self,from:Data(contentsOf:root.appendingPathComponent("Tests/fixtures/workbuddy-first-task-v1.json")))
try pack.validate()
var tutorialRun=TutorialSession(pack:pack)
var wb=Observation();wb.title="WorkBuddy";wb.activeTitle="WorkBuddy";wb.complete=true
wb.items=[item("WorkBuddy, 我帮你","",false,"AXHeading")]
check(tutorialRun.advance(wb,pack:pack) && tutorialRun.index==1,"new task opens only first tutorial stage")
wb.items=[item("","【教学练习 \(tutorialRun.run)】半条任务",false,"AXTextArea")]
check(!tutorialRun.advance(wb,pack:pack),"partial prompt never counts as ready to send")
wb.items=[item("",tutorialRun.expand(pack.steps[1].example!),false,"AXTextArea")]
check(tutorialRun.advance(wb,pack:pack) && tutorialRun.index==2,"complete prompt can move to send stage")
check(!tutorialRun.advance(wb,pack:pack),"unsent editor text cannot masquerade as submitted task")
let marker=item("【教学练习 \(tutorialRun.run)】","",false,"AXStaticText")
wb.items=[marker,item("","",false,"AXTextArea"),item("停止","",false,"AXButton")]
var partialRead=wb;partialRead.complete=false
check(!tutorialRun.advance(partialRead,pack:pack),"incomplete read cannot prove a control is absent")
check(tutorialRun.advance(wb,pack:pack) && tutorialRun.index==3,"submitted message moves to result waiting stage")
check(!tutorialRun.advance(wb,pack:pack,confirmed:true),"running task cannot be confirmed as complete")
wb.items=[marker,item("已确定事项","",false,"AXStaticText"),item("待办清单","",false,"AXStaticText"),item("待确认问题","",false,"AXStaticText"),item("点赞","",false,"AXButton")]
check(!tutorialRun.advance(wb,pack:pack),"generated answer waits for actual learner acknowledgement")
var unrelated=wb;unrelated.items.removeFirst()
check(!tutorialRun.advance(unrelated,pack:pack,confirmed:true),"another conversation cannot advance the active lesson")
check(tutorialRun.advance(wb,pack:pack,confirmed:true) && tutorialRun.acknowledgements==[4],"learner acknowledgement is recorded separately")
let beforePreview=tutorialRun.index
_ = tutorialRun.guidance(wb,pack:pack,preview:6)
check(tutorialRun.index==beforePreview,"preview does not skip real prerequisites")
wb.items=[marker,item("",pack.steps[4].example!,false,"AXTextArea")]
check(tutorialRun.advance(wb,pack:pack) && tutorialRun.index==5,"followup draft moves to send stage")
check(!tutorialRun.advance(wb,pack:pack),"followup draft alone is not a sent message")
wb.items=[marker,item(pack.steps[4].example!,"",false,"AXStaticText")]
check(tutorialRun.advance(wb,pack:pack) && tutorialRun.index==6,"submitted followup moves to final review")
check(!tutorialRun.ready(wb,pack:pack),"user prompt is excluded from answer checks")
wb.items.append(item("社区读书会：小林负责海报，周三前完成；小周负责报名表，周四前完成。预算800元，场 地 待 定。","",false,"AXStaticText"))
check(tutorialRun.ready(wb,pack:pack),"accessible text spacing does not hide final answer")
let restoredTutorial=try JSONDecoder().decode(TutorialSession.self,from:JSONEncoder().encode(tutorialRun))
check(restoredTutorial.index==6 && restoredTutorial.run==tutorialRun.run && restoredTutorial.compatible(with:pack),"restart preserves run identity and pending learner review")
var revised=pack;revised.revision+=1
check(!restoredTutorial.compatible(with:revised),"changed course revision cannot silently reuse old progress")
check(tutorialRun.advance(wb,pack:pack,confirmed:true) && tutorialRun.complete,"final completion requires visible answer plus acknowledgement")

// Clicktern 1.0.0 external-dock zero-occlusion layout tests
let mbpScreen = CGRect(x: 0, y: 66, width: 1470, height: 857)
let dockSize = CGSize(width: 276, height: 220)
let leftDoc = CGRect(x: 20, y: 98, width: 1080, height: 760)
let targetA = CGRect(x: 50, y: 620, width: 160, height: 34)
let targetB = CGRect(x: 820, y: 210, width: 120, height: 36)
let rightDockA = BubbleLayout.docked(document: leftDoc, target: targetA, screen: mbpScreen, size: dockSize)
let rightDockB = BubbleLayout.docked(document: leftDoc, target: targetB, screen: mbpScreen, size: dockSize)
check(rightDockA.mode == .outsideRight && rightDockA.isOutsideDocument && !rightDockA.frame.intersects(leftDoc)
      && rightDockA.frame.minX == leftDoc.maxX + BubbleLayout.dockGap && mbpScreen.contains(rightDockA.frame),
      "panel docks cleanly outside right edge of WorkBuddy with zero overlap")
check(rightDockA.frame == rightDockB.frame,
      "externally docked panel stays rock-steady across step target changes")

let rightDoc = CGRect(x: 420, y: 98, width: 1020, height: 760)
let leftDock = BubbleLayout.docked(document: rightDoc, target: targetA, screen: mbpScreen, size: dockSize)
check(leftDock.mode == .outsideLeft && leftDock.isOutsideDocument && !leftDock.frame.intersects(rightDoc)
      && leftDock.frame.maxX == rightDoc.minX - BubbleLayout.dockGap && mbpScreen.contains(leftDock.frame),
      "panel docks outside left edge when right side lacks room")

let wideDoc = CGRect(x: 61, y: 98, width: 1200, height: 800)
let yielded = BubbleLayout.gentleYieldFrame(document: wideDoc, screen: mbpScreen, panelWidth: dockSize.width)
check(yielded != nil && yielded!.width >= 840, "wide normal window computes a safe gentle-yield frame >= 840pt")
if let yielded {
    let afterYield = BubbleLayout.docked(document: yielded, target: targetA, screen: mbpScreen, size: dockSize)
    check(afterYield.mode == .outsideRight && !afterYield.frame.intersects(yielded),
          "yielding a wide window guarantees zero-overlap outside-right docking")
}
check(BubbleLayout.gentleYieldFrame(document: leftDoc, screen: mbpScreen, panelWidth: dockSize.width) == nil,
      "gentle yield does not touch windows that already have exterior dock space")
check(BubbleLayout.gentleYieldFrame(document: CGRect(x: 0, y: 0, width: 1024, height: 700),
                                    screen: CGRect(x: 0, y: 0, width: 1024, height: 768),
                                    panelWidth: dockSize.width) == nil,
      "gentle yield refuses to squeeze narrow displays below 840pt")

let externalScreenRect = CGRect(x: -1440, y: -100, width: 1440, height: 900)
check(BubbleLayout.screenIndex(for: CGRect(x: -1200, y: 100, width: 900, height: 600),
                               in: [mbpScreen, externalScreenRect]) == 1,
      "multi-display matching picks the screen holding WorkBuddy without cross-monitor drift")

let composer=CGRect(x:300,y:130,width:900,height:190)
let fullScreenDoc = CGRect(x:0,y:0,width:1440,height:900)
let fullScreenDocked = BubbleLayout.docked(document:fullScreenDoc,target:composer,screen:fullScreenDoc,size:CGSize(width:392,height:570))
check(fullScreenDocked.mode == .insideFallback && !fullScreenDocked.frame.intersects(composer),
      "fullscreen fallback avoids wide AI composer")
let leftScreen=CGRect(x:-1440,y:-100,width:1440,height:900)
let sidebarButton=CGRect(x:-1428,y:650,width:170,height:40)
let anchored=BubbleLayout.docked(document:leftScreen,target:sidebarButton,screen:leftScreen,size:CGSize(width:276,height:180))
check(anchored.mode == .insideFallback && leftScreen.contains(anchored.frame)
      && !anchored.frame.intersects(sidebarButton) && anchored.frame.minX >= leftScreen.midX,
      "fullscreen fallback on external display parks in upper-right safe zone away from left sidebar")
let cornerButton=CGRect(x:-75,y:-85,width:55,height:28)
let helpFrame=BubbleLayout.controller(document:leftScreen,target:cornerButton,screen:leftScreen,size:CGSize(width:320,height:410))
check(leftScreen.contains(helpFrame) && !helpFrame.intersects(cornerButton.insetBy(dx:-6,dy:-6)),
      "expanded help avoids the bottom corner send button")
let paragraph=item("","",false,"AXGroup")
let textParts=["社区读书会筹备：小林负责海报，周三前完成；小周负责报名表，周四前完成。预算800元","，","场","地","待","定","。"].map{item("",$0,false,"AXStaticText")}
var paragraphNodes=Dictionary(uniqueKeysWithValues:([paragraph]+textParts).map{($0.id,$0)})
var paragraphChildren=[paragraph.id:textParts.map(\.id)]
let blocks=AccessibleTextBlocks.collect(nodes:paragraphNodes,children:paragraphChildren)
var splitAnswer=wb;splitAnswer.items=[marker]+textParts+blocks
check(blocks.count==1 && restoredTutorial.ready(splitAnswer,pack:pack),"fragmented Electron answer remains verifiable as one paragraph")
let composerNode=item("","场地待定",false,"AXTextArea")
paragraphNodes[composerNode.id]=composerNode;paragraphChildren[paragraph.id]!.append(composerNode.id)
check(AccessibleTextBlocks.collect(nodes:paragraphNodes,children:paragraphChildren).isEmpty,"text blocks never combine a draft composer with an answer")
paragraphChildren[paragraph.id]=textParts.map(\.id)+["missing-node"]
check(AccessibleTextBlocks.collect(nodes:paragraphNodes,children:paragraphChildren).isEmpty,"missing text descendants cannot fabricate a complete paragraph")
let actionNode=item("复制","",false,"AXButton")
paragraphNodes[actionNode.id]=actionNode;paragraphChildren[paragraph.id]=textParts.map(\.id)+[actionNode.id]
check(AccessibleTextBlocks.collect(nodes:paragraphNodes,children:paragraphChildren).isEmpty,"message groups containing controls are not merged into answer text")

check(!tutorialRun.guidance(wb,pack:pack).evidence.contains("两轮"),"legacy packs receive a generic truthful completion message")
let completionPreview=tutorialRun.guidance(wb,pack:pack,preview:pack.steps.count)
check(completionPreview.title=="完成页预览" && completionPreview.evidence.contains("不算完成") && !completionPreview.instruction.contains("你已"),"previewing a completion page does not claim success")

let advanced = root.appendingPathComponent("CourseLab/workbuddy/advanced")
let advancedCases: [(String, [[(String, String)]])] = [
    ("reconcile", [
        [("首轮可结算合计：684元", "AXTextBlock")],
        [("补单后可结算合计：1104元", "AXTextBlock")]
    ]),
    ("versioned-delivery", [
        [("试点复盘-v1-{{run}}.md", "AXLink")],
        [("试点复盘-v2-{{run}}.md", "AXLink")]
    ]),
    ("automation-check", [
        [("状态：可生成草稿", "AXStaticText"), ("R3 客户反馈待回复", "AXStaticText")],
        [("状态：待补录", "AXStaticText")],
        [("状态：跳过重复", "AXStaticText"), ("：RUN-W48-01（2026-W48 同周成功回执）。该回执已存在，并且本周草稿已经生成。", "AXStaticText")]
    ])
]
for (slug, rounds) in advancedCases {
    let url = advanced.appendingPathComponent("workbuddy-advanced-\(slug).json")
    let pack = try JSONDecoder().decode(TutorialPack.self, from: Data(contentsOf: url))
    try pack.validate()
    check(pack.steps.count == 1 + 4 * rounds.count, "\(slug) has a complete sequence for each round")
    var session = TutorialSession(pack: pack)
    var view = Observation()
    view.title = pack.windowTitle
    view.complete = true
    view.items = [item("WorkBuddy, 我帮你", "", false, "AXHeading"),item("", "", false, "AXTextArea")]
    check(!session.advance(view, pack: pack), "\(slug) waits for the learner to start a new task")
    check(session.advance(view, pack: pack, confirmed: true), "\(slug) starts from the new task screen")
    var completedReplies = [UIItem]()
    for (round, answer) in rounds.enumerated() {
        let reviewIndex = (round + 1) * 4
        let copyIndex = reviewIndex - 3
        let prompt = session.expand(pack.steps[copyIndex].example ?? "")
        let firstLine = String(prompt.prefix(while: { !$0.isNewline }))
        let earlierPrompts = pack.steps.prefix(copyIndex).compactMap(\.example)
        view.items = earlierPrompts.map { item(session.expand($0), "", false, "AXStaticText") }
        let previousItems = view.items + completedReplies
        check(session.copied(pack: pack), "\(slug) round \(round+1) copies its own material")
        view.items = previousItems + [item(firstLine)]
        check(!session.advance(view, pack: pack), "\(slug) round \(round+1) rejects a truncated paste")
        view.items = previousItems + [item(prompt)]
        check(session.advance(view, pack: pack), "\(slug) round \(round+1) recognizes the full paste")
        check(!session.advance(view, pack: pack), "\(slug) round \(round+1) waits for actual send")
        view.items = previousItems + [item(prompt, "", false, "AXStaticText")]
        check(session.advance(view, pack: pack), "\(slug) round \(round+1) recognizes the sent prompt")
        let prompts = pack.steps.prefix(reviewIndex).compactMap(\.example)
        view.items = prompts.map { item(session.expand($0), "", false, "AXStaticText") }
        let promptCount = view.items.count
        view.items += completedReplies
        check(!session.ready(view, pack: pack), "\(slug) round \(round+1) rejects prompt text and earlier answers")
        let reply = answer.map { item(session.expand($0.0), "", false, $0.1) }
        if slug == "reconcile" {
            let label = round == 0 ? "首轮可结算合计" : "补单后可结算合计"
            let amount = round == 0 ? "684" : "1104"
            for wrong in ["1" + amount + "元", "-" + amount + "元", "8." + amount + "元",
                          "2," + amount + "元", "0元（旧合计：" + amount + "元）"] {
                var wrongView = view
                let line = item(label + "：" + wrong, "", false, "AXTextBlock")
                wrongView.items.append(line)
                check(!session.ready(wrongView, pack: pack) &&
                      pack.steps[reviewIndex].target?.matches(line, run: session.run) == false,
                      "reconciliation round \(round + 1) rejects incorrect total \(wrong)")
            }
            var alternateView = view
            let formatted = round == 0 ? "684" : "1,104"
            alternateView.items.append(item(label + ": " + formatted + " 元", "", false, "AXTextBlock"))
            check(session.ready(alternateView, pack: pack), "reconciliation accepts the formatted total on its own line")
        }
        if slug == "automation-check" && reply.count == 2 {
            var statusOnly = view
            statusOnly.items += prompt.components(separatedBy: .newlines).map { item($0, "", false, "AXStaticText") }
            statusOnly.items.append(reply[0])
            check(!session.ready(statusOnly, pack: pack), "\(slug) round \(round+1) cannot cite a record from the learner's prompt as the model's response")
        }
        view.items += reply
        check(session.ready(view, pack: pack), "\(slug) round \(round+1) recognizes current evidence")
        check(!session.advance(view, pack: pack), "\(slug) round \(round+1) still requires a learner check")
        var otherRun = view
        otherRun.items.removeFirst(promptCount)
        check(!session.ready(otherRun, pack: pack), "\(slug) round \(round+1) stays tied to this conversation")
        view.items.append(item("停止", "", false, "AXButton"))
        check(!session.ready(view, pack: pack), "\(slug) round \(round+1) waits for generation to finish")
        view.items.removeLast()
        if slug == "versioned-delivery" {
            var fileNamesOnly = view
            fileNamesOnly.items.removeLast()
            fileNamesOnly.items.append(item(session.expand(answer[0].0), "", false, "AXStaticText"))
            fileNamesOnly.items.append(item(answer[0].0.replacingOccurrences(of: "{{run}}", with: "COACH-OLD"), "", false, "AXLink"))
            fileNamesOnly.items.append(item(answer[0].0.replacingOccurrences(of: "{{run}}", with: "COACH-OLD") + " 关闭", "", false, "AXRadioButton"))
            check(!session.ready(fileNamesOnly, pack: pack), "\(slug) round \(round+1) rejects a bare filename and an old file link")
            let previewTab = item(session.expand(answer[0].0) + " 关闭", "", false, "AXRadioButton")
            fileNamesOnly.items.append(previewTab)
            check(session.ready(fileNamesOnly, pack: pack), "\(slug) round \(round+1) recognizes WorkBuddy's open preview tab")
            check(pack.steps[reviewIndex].target?.matches(previewTab, run: session.run) == true, "\(slug) round \(round+1) can point to that tab")
        }
        check(session.advance(view, pack: pack, confirmed: true), "\(slug) round \(round+1) records the result review")
        completedReplies += reply
    }
    check(session.complete && session.index == pack.steps.count, "\(slug) reaches completion after the full sequence")
}
// Recovery must work even when accessibility is unavailable; it cannot masquerade as observation.
let currentPack=try JSONDecoder().decode(TutorialPack.self,from:Data(contentsOf:root.appendingPathComponent("Courses/workbuddy-first-task.json")))
try currentPack.validate()
let courseDir = root.appendingPathComponent("CourseLab/workbuddy/advanced")
let advancedJSON = try FileManager.default.contentsOfDirectory(at:courseDir,includingPropertiesForKeys:nil).filter { $0.pathExtension == "json" }
let adaptationPacks = try [currentPack] + advancedJSON.map { try JSONDecoder().decode(TutorialPack.self,from:Data(contentsOf:$0)) }
check(adaptationPacks.count == 4, "check compatibility scenarios for all four bundled courses")
let wbWindow = CGRect(x:135,y:62,width:1200,height:800)
var split = item("导航宽度已改名","",false,"AXSplitter")
split.rect = CGRect(x:413,y:62,width:4,height:800)
var sidebarEntry = item("新建任务","1",true,"AXRadioButton")
sidebarEntry.rect = CGRect(x:160,y:130,width:180,height:30)
var taskEditor = item("","",false,"AXTextArea")
taskEditor.rect = CGRect(x:560,y:730,width:440,height:100)
check(WorkBuddyControls.chatRegion(window:wbWindow,items:[taskEditor,split,sidebarEntry])?.minX == 417,
      "a renamed divider still identifies the real chat pane")
sidebarEntry.rect.origin.x = 1000
taskEditor.rect.origin.x = 160
taskEditor.rect.size.width = 160
check(WorkBuddyControls.chatRegion(window:wbWindow,items:[split,sidebarEntry,taskEditor])?.maxX == 413,
      "the sidebar and chat can move to opposite sides")
check(WorkBuddyControls.chatRegion(window:wbWindow,items:[split,taskEditor]) == nil,
      "an unknown splitter alone cannot identify a conversation")
check(WorkBuddyControls.chatRegion(window:wbWindow,items:[split,sidebarEntry]) == nil,
      "an unrelated split and a sidebar link alone cannot identify a conversation")
for course in adaptationPacks {
    var run = TutorialSession(pack:course)
    var page = Observation()
    page.title = course.windowTitle
    page.complete = true
    page.contentRegion = CGRect(x:300,y:0,width:900,height:850)
    var nav = item("新建对话","1",true,"AXRadioButton")
    var editor = item("","换了提示文案",false,"AXTextField")
    editor.placeholder = "换了提示文案"
    editor.rect = CGRect(x:510,y:560,width:330,height:48)
    page.items = [nav,editor]
    check(run.ready(page,pack:course), "\(course.id) accepts a selected new task and native placeholder after a UI update")
    nav.selected = false
    nav.value = "0"
    page.items[0] = nav
    check(!run.ready(page,pack:course), "\(course.id) a permanent navigation control cannot designate an old conversation as empty")
    page.items[0].selected = true
    page.items[1].value = "这是已有草稿"
    check(!run.ready(page,pack:course) && run.guidance(page,pack:course).instruction.contains("草稿"), "\(course.id) keeps an existing draft")
    page.items = [nav]
    page.items[0].selected = true
    check(run.controlIssue(in:page,pack:course)?.contains("输入框") == true, "\(course.id) identifies the missing editor on a recognized new-task page")
    run.index = 3
    editor.value = run.expand(course.material(at:run.index)!)
    var send = item("","",false,"AXButton")
    send.detail = "发送消息 · 快捷键说明"
    send.rect = CGRect(x:710,y:390,width:44,height:32)
    var lookalike = send
    lookalike.id = "file-action"
    lookalike.detail = "发送文件"
    page.items = [lookalike,editor,send]
    check(run.guidance(page,pack:course).target?.rect == send.rect && run.controlIssue(in:page,pack:course) == nil,
          "\(course.id) points to the moved and renamed Send button")
    page.items.removeLast()
    check(run.controlIssue(in:page,pack:course)?.contains("没找到") == true && run.guidance(page,pack:course).target == nil,
          "\(course.id) reports only the current missing Send control and ignores Send File")
    page.complete = false
    check(run.controlIssue(in:page,pack:course) == nil, "\(course.id) does not diagnose a partial scan as a broken course")
    page.complete = true
    var second = send
    second.id = "second-button"
    second.rect.origin.x += 70
    page.items += [send,second]
    check(run.guidance(page,pack:course).target == nil && run.controlIssue(in:page,pack:course)?.contains("无法确定") == true,
          "\(course.id) stops when two Send buttons are equally plausible")
    page.items[page.items.count-1].rect.origin.x = 40
    check(run.guidance(page,pack:course).target?.id == send.id, "\(course.id) ignores a same-name sidebar control")
    page.items[1].value += "私人文字"
    check(run.guidance(page,pack:course).target == nil && run.controlIssue(in:page,pack:course) == nil,
          "\(course.id) protects unrelated text without reporting a compatibility problem")
}
var current=TutorialSession(pack:currentPack)
var home=Observation();home.title="WorkBuddy";home.complete=true;home.items=[item("WorkBuddy, 我帮你","",false,"AXHeading")]
check(!current.ready(home,pack:currentPack),"landing page alone cannot prove an empty editor")
home.items.append(item("", "尚未发送的个人草稿", false, "AXTextArea"))
check(!current.ready(home,pack:currentPack),"a composer with a draft never passes the blank-task check")
check(current.guidance(home,pack:currentPack).instruction.contains("草稿"),"existing draft has a visible recovery instruction")
home.items[1].value="\u{FEFF}\n今天帮你做些什么？@ 添加上下文，/调用技能与指令"
check(current.ready(home,pack:currentPack),"the WorkBuddy placeholder is recognized as an empty editor")
var sendSession=TutorialSession(pack:currentPack)
sendSession.index=3
let practiceMessage=sendSession.expand(currentPack.material(at:3)!)
let sendButton=item("发送","",false,"AXButton")
var sendView=home
sendView.items=[sendButton,item("",practiceMessage,false,"AXTextArea")]
check(sendSession.guidance(sendView,pack:currentPack).target?.id==sendButton.id,"only the complete exercise draft highlights Send")
sendView.items[1].value=practiceMessage+"还有一段私人草稿"
let unsafeSend=sendSession.guidance(sendView,pack:currentPack)
check(unsafeSend.target==nil && unsafeSend.instruction.contains("保留草稿"),"modified draft never gets a Send instruction or highlight")
sendView.items=[sendButton,item("","",false,"AXTextArea"),item("",practiceMessage,false,"AXStaticText")]
let sent=sendSession.guidance(sendView,pack:currentPack)
check(sent.target==nil && sent.instruction.contains("已发出"),"a submitted exercise waits without pointing at Send again")
home.items[1].value=""
check(!current.advance(home,pack:currentPack),"opening a lesson on an existing homepage never silently skips step one")
check(current.advance(home,pack:currentPack,confirmed:true) && current.index==1,"learner explicitly starts from visible new-task page")
check(!current.advance(home,pack:currentPack),"a copy step requires the learner to click copy")
check(current.copied(pack:currentPack) && current.index==2,"successful clipboard write advances only the copy stage")
check(!current.copied(pack:currentPack),"re-copying on the paste stage cannot advance it")
check(!current.confirmManually(pack:currentPack,expectedIndex:1),"a stale manual-confirmation dialog cannot skip the next step")
check(current.confirmManually(pack:currentPack,expectedIndex:2) && current.index==3,"manual recovery advances despite absent observation")
check(current.records?.last?.method=="manual" && current.completionSummary.contains("手动继续 1"),"manual recovery is never reported as automatic validation")
let recover=try JSONDecoder().decode(TutorialSession.self,from:JSONEncoder().encode(current))
check(recover.index==3 && recover.records?.last?.method=="manual" && recover.run==current.run,"restart preserves step identity and completion source")
var oldRecord=try JSONSerialization.jsonObject(with:JSONEncoder().encode(current)) as! [String:Any]
oldRecord.removeValue(forKey:"records")
let legacyRecord=try JSONDecoder().decode(TutorialSession.self,from:JSONSerialization.data(withJSONObject:oldRecord))
check(legacyRecord.index==current.index && legacyRecord.records==nil,"old sessions without completion sources still decode")
do {
    let suite = "ClickternTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let bookmarks = TutorialBookmarks(defaults: defaults)
    let firstURL = dir.appendingPathComponent("first.session.json")
    try JSONEncoder().encode(legacyRecord).write(to: firstURL)
    defaults.set(firstURL.path, forKey: "exercise")
    defaults.set(currentPack.id, forKey: "lesson")
    bookmarks.migrateLastExercise()

    let secondPack = try JSONDecoder().decode(TutorialPack.self, from: Data(contentsOf:
        advanced.appendingPathComponent("workbuddy-advanced-reconcile.json")))
    var second = TutorialSession(pack: secondPack)
    second.index = secondPack.steps.count
    second.complete = true
    let secondURL = dir.appendingPathComponent("second.session.json")
    try JSONEncoder().encode(second).write(to: secondURL)
    bookmarks.remember(secondURL, for: secondPack.id)

    let reopened = TutorialBookmarks(defaults: UserDefaults(suiteName: suite)!)
    func stored(_ pack: TutorialPack) -> TutorialSession? {
        if case .saved(_, let session) = reopened.progress(for: pack) { return session }
        return nil
    }
    check(stored(currentPack)?.run == legacyRecord.run && stored(currentPack)?.index == legacyRecord.index,
          "opening another course preserves the migrated legacy lesson and exact step")
    check(stored(secondPack)?.complete == true && stored(secondPack)?.run == second.run,
          "restarting restores the second course's own completed run")
    var updated = secondPack
    updated.revision += 1
    check(stored(updated) == nil, "an updated course does not load a bookmark for an incompatible revision")

    let next = TutorialSession(pack: currentPack)
    let nextURL = dir.appendingPathComponent("new.session.json")
    try JSONEncoder().encode(next).write(to: nextURL)
    reopened.remember(nextURL, for: currentPack.id)
    check(stored(currentPack)?.run == next.run && FileManager.default.fileExists(atPath: firstURL.path),
          "starting a fresh run retains the old file and updates only this course")
    reopened.remember(nextURL, for: secondPack.id)
    check(stored(secondPack) == nil, "a bookmark cannot load progress from a different course")
    try FileManager.default.removeItem(at: nextURL)
    if case .unavailable = reopened.progress(for: currentPack) {
        check(true, "a missing session is distinct from a course with no prior run")
    } else { check(false, "a missing session is distinct from a course with no prior run") }
}
var unread=home;unread.complete=false
check(!TutorialSession(pack:currentPack).ready(unread,pack:currentPack),"an incomplete tree cannot validate even a positive condition")
let t=Date(timeIntervalSince1970:1000)
var pace=TutorialPacer();pace.reset(now:t)
var scan=home;scan.timestamp=t.addingTimeInterval(1)
check(!pace.accepts(scan,ready:true,now:scan.timestamp),"new instructions remain visible before evaluating")
scan.timestamp=t.addingTimeInterval(2)
check(!pace.accepts(scan,ready:true,now:scan.timestamp),"one successful scan alone is not stable evidence")
check(!pace.accepts(scan,ready:true,now:scan.timestamp),"re-rendering a view cannot reuse a scan to advance")
scan.timestamp=t.addingTimeInterval(3)
check(pace.accepts(scan,ready:true,now:scan.timestamp),"two fresh successful scans allow one transition")
pace.reset(now:t.addingTimeInterval(3))
check(!pace.accepts(scan,ready:true,now:t.addingTimeInterval(5)),"old scan cannot advance the next step")
scan.timestamp=t.addingTimeInterval(6)
check(!pace.accepts(scan,ready:true,now:t.addingTimeInterval(10)),"stale coordinates and completion evidence are rejected")
var finalManual=TutorialSession(pack:currentPack);finalManual.index=currentPack.steps.count-1
check(finalManual.confirmManually(pack:currentPack,expectedIndex:finalManual.index) && finalManual.complete,"final manual review can finish without a working reader")
check(finalManual.guidance(Observation(),pack:currentPack).evidence.contains("未经自动验证"),"manual completion page states its verification limit")
var sidebarOnly=wb
sidebarOnly.contentRegion=CGRect(x:300,y:0,width:1000,height:1000)
sidebarOnly.items=[marker,item("WorkBuddy","",false,"AXStaticText")]
check(!restoredTutorial.bound(to:sidebarOnly,pack:pack),"practice marker in sidebar cannot bind another conversation")
check(restoredTutorial.guidance(sidebarOnly,pack:pack).evidence.contains(restoredTutorial.run),
      "a learner in another WorkBuddy task sees which exercise to reopen")
var mainMarker=marker;mainMarker.rect=CGRect(x:400,y:150,width:100,height:30)
sidebarOnly.items.append(mainMarker)
check(restoredTutorial.bound(to:sidebarOnly,pack:pack),"practice marker in main conversation binds the current lesson")
try checkFeatureCourses(root: root)
print("\(failures) failures")
exit(failures == 0 ? 0:1)
