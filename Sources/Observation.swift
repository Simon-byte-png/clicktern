import AppKit
import ApplicationServices
import ScreenCaptureKit
import Vision

struct UIItem: Identifiable, Codable {
    var id: String
    var identifier: String = ""
    var role: String
    var title: String
    var detail: String
    var value: String
    var rect: CGRect
    var enabled: Bool
    var selected: Bool
    var source: String
    var placeholder: String? = nil
    var domClasses: [String]? = nil
    var isWorkspacePicker: Bool {
        ["AXPopUpButton","AXButton","AXComboBox"].contains(role) &&
            domClasses?.contains(where: { $0 == "cr-workspace-picker" || $0 == "cr-workspace-picker__main-trigger" }) == true
    }
    var text: String { [title, detail, value].filter { !$0.isEmpty }.joined(separator: " | ") }
}

// WorkBuddy exposes buttons by their accessibility label. Coordinates are read
// afresh from the matched element so resizing or moving a control is harmless.
enum WorkBuddyControls {
    private static func named(_ item: UIItem, _ names: [String]) -> Bool {
        let description = item.detail.components(separatedBy: " · ").first ?? ""
        return [item.title, description].contains { names.contains($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    static func isNewTask(_ item: UIItem) -> Bool {
        ["AXRadioButton", "AXButton"].contains(item.role) && named(item, ["新建任务", "新建对话"])
    }

    static func isSend(_ item: UIItem) -> Bool {
        item.role == "AXButton" && named(item, ["发送", "发送消息"])
    }

    static func isComposer(_ item: UIItem) -> Bool {
        ["AXTextArea", "AXTextField"].contains(item.role)
    }

    static func onlyComposer(in pane: Observation) -> UIItem? {
        let editors = pane.items.filter { isComposer($0) && $0.enabled }
        return editors.count == 1 ? editors[0] : nil
    }

    static func chatRegion(window: CGRect, items: [UIItem]) -> CGRect? {
        let nav = items.filter(isNewTask)
        let editors = items.filter(isComposer)
        let splits = items.filter { $0.role == "AXSplitter" }
        var candidates = [CGRect]()
        for split in splits {
            let bar = split.rect.intersection(window)
            guard !bar.isEmpty, bar.height > bar.width, bar.height >= window.height * 0.45 else { continue }
            let left = CGRect(x:window.minX,y:window.minY,width:bar.minX-window.minX,height:window.height)
            let right = CGRect(x:bar.maxX,y:window.minY,width:window.maxX-bar.maxX,height:window.height)
            let knownDivider = split.text.contains("调整导航宽度")
            for (chat, sidebar) in [(left,right), (right,left)] {
                func contains(_ area: CGRect, _ item: UIItem) -> Bool {
                    area.contains(CGPoint(x:item.rect.midX,y:item.rect.midY))
                }
                let hasNav = nav.count == 1 && contains(sidebar,nav[0])
                let hasEditor = editors.contains { contains(chat,$0) }
                if nav.contains(where: { contains(chat,$0) }) { continue }
                if (knownDivider && (hasNav || (nav.isEmpty && editors.count == 1 && hasEditor)))
                    || (hasNav && hasEditor && !editors.contains(where: { contains(sidebar,$0) })) {
                    candidates.append(chat)
                }
            }
        }
        return candidates.count == 1 ? candidates[0] : nil
    }
}

struct Observation {
    var items: [UIItem] = []
    var window: CGRect = .zero
    var title = ""
    var interactionRegion:CGRect = .zero
    var focusedValue = ""
    var selectedText = ""
    var activeTitle = ""
    var complete = false
    var timestamp = Date()
    var contentRegion:CGRect?
    // Native Open panels are examined only for the folder-selection exercise.
    // Never enumerate the filenames or copy the selection from the system panel.
    var folderPanelOpen = false
    func featureWindow() -> Observation {
        var visible = self
        visible.items = items.filter { !$0.rect.isEmpty && $0.rect.intersects(window) && $0.source != "OCR" && $0.source != "画面文字" }
        return visible
    }
    func tutorialContent()->Observation {
        guard let region=contentRegion else{return self}
        var scoped=self
        scoped.items=items.filter{region.contains(CGPoint(x:$0.rect.midX,y:$0.rect.midY))}
        return scoped
    }
}

// Electron may expose one paragraph as dozens of sibling text spans while
// streaming. Join only all-text subtrees, never a composer or a whole message
// containing controls; the original items remain available for exact matches.
enum AccessibleTextBlocks {
    static func collect(nodes:[String:UIItem],children:[String:[String]])->[UIItem] {
        func fragment(_ id:String,_ depth:Int)->(String,Int)? {
            guard depth<12,let node=nodes[id] else{return nil}
            if node.role == "AXStaticText" {
                let text=node.value.isEmpty ? node.title:node.value
                return text.isEmpty ? nil:(text,1)
            }
            guard node.role == "AXGroup",let ids=children[id],!ids.isEmpty,ids.count<=160 else{return nil}
            var text="",leaves=0
            for child in ids {
                guard let part=fragment(child,depth+1) else{return nil}
                text += part.0;leaves += part.1
                if text.count>700 {return nil}
            }
            return (text,leaves)
        }
        return nodes.values.sorted{$0.id<$1.id}.compactMap {node in
            guard node.role == "AXGroup",node.rect.width>0,node.rect.height>0,
                  let part=fragment(node.id,0),part.1>1 else{return nil}
            var block=node;block.id="text-block-"+node.id;block.role="AXTextBlock"
            block.title="";block.detail="";block.value=part.0
            return block
        }
    }
}

enum AccessibilityReader {
    static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }
    static func string(_ element: AXUIElement, _ key: String) -> String {
        guard let value = attribute(element, key) else { return "" }
        if let text = value as? String { return String(text.prefix(700)) }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }
    static func elements(_ element: AXUIElement, _ key: String, limit: Int = 120) -> [AXUIElement] {
        var count: CFIndex = 0
        guard AXUIElementGetAttributeValueCount(element, key as CFString, &count) == .success, count > 0 else { return [] }
        var array: CFArray?
        guard AXUIElementCopyAttributeValues(element, key as CFString, 0, min(count,limit), &array) == .success else { return [] }
        return array as? [AXUIElement] ?? []
    }
    static func bounds(_ element: AXUIElement) -> CGRect {
        var point = CGPoint.zero
        var size = CGSize.zero
        if let p = attribute(element, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID() {
            AXValueGetValue(p as! AXValue, .cgPoint, &point)
        }
        if let s = attribute(element, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() {
            AXValueGetValue(s as! AXValue, .cgSize, &size)
        }
        return CGRect(origin:point,size:size)
    }
    private static func hasOpenPanel(_ app: AXUIElement, main: AXUIElement, windows: [AXUIElement]) -> Bool {
        var candidates = elements(main, "AXSheets", limit:4)
        candidates += elements(main,kAXChildrenAttribute,limit:30).filter { string($0,kAXRoleAttribute) == "AXSheet" }
        candidates += windows.filter { !CFEqual($0,main) }
        if let focused = attribute(app,kAXFocusedWindowAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID(), !CFEqual(focused,main) {
            candidates.append(focused as! AXUIElement)
        }
        return candidates.contains { panel in
            let identifier = string(panel,kAXIdentifierAttribute).lowercased()
            if identifier == "open-panel" || identifier == "nsopenpanel" { return true }
            guard let button = attribute(panel,kAXDefaultButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
            let labels = ["打开","选择","选取","选择文件夹","Open","Choose","Choose Folder","Select Folder"]
            return labels.contains(string(button as! AXUIElement,kAXTitleAttribute))
        }
    }

    static func namedWindow(_ app: AXUIElement, windows: [AXUIElement], documentName: String, allowMainFallback: Bool) -> AXUIElement? {
        let baseName=(documentName as NSString).deletingPathExtension
        func matchesDocument(_ candidate: AXUIElement) -> Bool {
            let name = string(candidate,kAXTitleAttribute)
            return name == documentName || name == baseName
        }
        var main = windows.first(where: matchesDocument)
        // Electron sometimes reports an empty AXWindows list while its named
        // main window remains available through AXMainWindow.
        if allowMainFallback && main == nil {
            for key in [kAXMainWindowAttribute,kAXFocusedWindowAttribute] {
                guard let raw = attribute(app,key), CFGetTypeID(raw) == AXUIElementGetTypeID() else { continue }
                let candidate = raw as! AXUIElement
                if matchesDocument(candidate) { main = candidate; break }
            }
        }
        return main
    }

    static func read(pid: pid_t, documentName: String, dialogs:[String] = ["Sort","排序"], watchedTexts:[String] = [], webContent:Bool=false, watchingFolderPicker: Bool=false) -> Observation {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        if webContent {
            // Electron's documented assistive-technology switch exposes its
            // web content through the already-authorized native AX interface.
            AXUIElementSetAttributeValue(app,"AXManualAccessibility" as CFString,kCFBooleanTrue)
        }
        var result = Observation()
        let windows = elements(app,kAXWindowsAttribute,limit:30)
        let main = namedWindow(app, windows:windows, documentName:documentName, allowMainFallback:webContent)
        if let main { result.window = bounds(main); result.title = string(main,kAXTitleAttribute) }
        guard let main else { return result }
        if (attribute(main,kAXMinimizedAttribute) as? Bool) == true {return Observation()}
        if watchingFolderPicker, hasOpenPanel(app,main:main,windows:windows) {
            result.folderPanelOpen = true
            result.complete = true
            return result
        }
        func anotherWindowIsFocused() -> Bool {
            guard webContent, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let focused = attribute(app,kAXFocusedWindowAttribute) else { return false }
            return !CFEqual(focused,main)
        }
        if anotherWindowIsFocused() { return Observation() }
        // Electron clears AXFocusedWindow when our confirmation panel takes
        // focus. The explicitly selected WorkBuddy window remains readable.
        let front:CFTypeRef? = webContent ? main:attribute(app,kAXFocusedWindowAttribute)
        let frontTitle = front.map { string($0 as! AXUIElement,kAXTitleAttribute) } ?? ""
        let baseName = (documentName as NSString).deletingPathExtension
        guard frontTitle == documentName || frontTitle == baseName || dialogs.contains(frontTitle) else { return Observation() }
        result.activeTitle=frontTitle
        if let focused=attribute(app,kAXFocusedUIElementAttribute),CFGetTypeID(focused)==AXUIElementGetTypeID(){
            result.focusedValue=string(focused as! AXUIElement,kAXValueAttribute)
            result.selectedText=string(focused as! AXUIElement,kAXSelectedTextAttribute)
        }
        result.interactionRegion = front.map{bounds($0 as! AXUIElement)} ?? result.window
        let allowed = [main] + ((dialogs.contains(frontTitle) && front != nil) ? [front as! AXUIElement] : [])
        var queue: [(AXUIElement,Int)] = allowed.map {($0,0)}
        if webContent,let raw=attribute(app,kAXFocusedUIElementAttribute),CFGetTypeID(raw)==AXUIElementGetTypeID() {
            var focus=raw as! AXUIElement
            for _ in 0..<4 {
                queue.insert((focus,0),at:0)
                guard let parent=attribute(focus,kAXParentAttribute),CFGetTypeID(parent)==AXUIElementGetTypeID() else{break}
                let next=parent as! AXUIElement
                if string(next,kAXRoleAttribute)=="AXApplication" {break}
                focus=next
            }
        }
        if let menu=attribute(app,kAXMenuBarAttribute),CFGetTypeID(menu)==AXUIElementGetTypeID(){queue.append((menu as! AXUIElement,0))}
        var seen = Set<CFHashCode>()
        var textNodes=[String:UIItem](),textChildren=[String:[String]]()
        var cursor=0
        let deadline=Date().addingTimeInterval(webContent ? 4.0:3.0)
        let maxDepth=webContent ? 48:18
        var truncated=false
        while cursor<queue.count && cursor<(webContent ? 2000:1000) && Date()<deadline {
            let (element,depth)=queue[cursor]; cursor += 1
            let hash=CFHash(element)
            if seen.contains(hash) { continue }
            seen.insert(hash)
            let role=string(element,kAXRoleAttribute)
            let rect=bounds(element)
            let title=string(element,kAXTitleAttribute)
            let desc=string(element,kAXDescriptionAttribute)
            let help=string(element,kAXHelpAttribute)
            let value=string(element,kAXValueAttribute)
            let enabled=(attribute(element,kAXEnabledAttribute) as? Bool) ?? true
            let selected=(attribute(element,kAXSelectedAttribute) as? Bool) ?? false
            var identifier = string(element,kAXIdentifierAttribute)
            if webContent && identifier.isEmpty { identifier = string(element,"AXDOMIdentifier") }
            var item=UIItem(id:"ax-\(hash)",identifier:identifier,role:role,title:title,detail:[desc,help].filter{!$0.isEmpty}.joined(separator:" · "),value:value,rect:rect,enabled:enabled,selected:selected,source:"辅助功能")
            if webContent { item.domClasses = attribute(element,"AXDOMClassList") as? [String] }
            if webContent && (WorkBuddyControls.isComposer(item) || role == "AXSearchField" || role == "AXComboBox") {
                item.placeholder = string(element, kAXPlaceholderValueAttribute)
            }
            if rect.width>0 && rect.height>0 {result.items.append(item)}
            if webContent {textNodes[item.id]=item}
            if role == "AXTextArea" && !watchedTexts.isEmpty {
                let documentSelection=string(element,kAXSelectedTextAttribute)
                if !documentSelection.isEmpty {result.selectedText=documentSelection}
                let content=string(element,kAXValueAttribute) as NSString
                for phrase in watchedTexts {
                    let found=content.range(of:phrase)
                    guard found.location != NSNotFound else{continue}
                    var range=CFRange(location:found.location,length:found.length)
                    guard let rangeValue=AXValueCreate(.cfRange,&range) else{continue}
                    var raw:CFTypeRef?
                    if AXUIElementCopyParameterizedAttributeValue(element,kAXBoundsForRangeParameterizedAttribute as CFString,rangeValue,&raw) == .success,let raw,CFGetTypeID(raw)==AXValueGetTypeID(){
                        var box=CGRect.zero;AXValueGetValue(raw as! AXValue,.cgRect,&box)
                        if box.width>0 && box.height>0 {result.items.append(UIItem(id:"text-\(phrase)",role:"AXTextRange",title:phrase,detail:"实际文字范围",value:phrase,rect:box,enabled:true,selected:result.selectedText.contains(phrase),source:"辅助功能"))}
                    }
                }
            }
            if depth<maxDepth && !(role == "AXMenu" && (rect.width<=0 || rect.height<=0)) {
                let childLimit = role == "AXTable" ? 160 : 150
                var children=elements(element,webContent ? kAXChildrenAttribute:kAXVisibleChildrenAttribute,limit:childLimit)
                if children.isEmpty { children=elements(element,kAXChildrenAttribute,limit:childLimit) }
                if webContent && children.count>=childLimit {truncated=true}
                if webContent {textChildren[item.id]=children.map{"ax-\(CFHash($0))"}}
                queue.append(contentsOf:children.map{($0,depth+1)})
            } else if depth>=maxDepth {truncated=true}
        }
        result.complete = cursor >= queue.count && !truncated
        if webContent {result.items += AccessibleTextBlocks.collect(nodes:textNodes,children:textChildren)}
        if webContent {
            result.contentRegion = WorkBuddyControls.chatRegion(window:result.window,items:result.items)
        }
        // A scan can take several seconds. Freshness starts when it finishes,
        // provided the window has not moved while its children were read.
        if bounds(main) != result.window || anotherWindowIsFocused() {result.complete=false;result.items=[]}
        result.timestamp=Date()
        return result
    }

    /// Gently shifts/narrows a normal (non-fullscreen) window once to create a clean outside dock slot.
    @discardableResult
    static func applyGentleYield(pid: pid_t, documentName: String, toQuartzFrame target: CGRect) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let windows = elements(app, kAXWindowsAttribute, limit: 30)
        guard let main = namedWindow(app, windows: windows, documentName: documentName, allowMainFallback: true) else {
            return false
        }
        if (attribute(main, kAXMinimizedAttribute) as? Bool) == true { return false }
        if (attribute(main, "AXFullScreen") as? Bool) == true { return false }

        var posSettable: DarwinBoolean = false
        var sizeSettable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(main, kAXPositionAttribute as CFString, &posSettable) == .success,
              AXUIElementIsAttributeSettable(main, kAXSizeAttribute as CFString, &sizeSettable) == .success,
              posSettable.boolValue, sizeSettable.boolValue else {
            return false
        }

        var origin = target.origin
        var size = target.size
        guard let posVal = AXValueCreate(.cgPoint, &origin),
              let sizeVal = AXValueCreate(.cgSize, &size) else { return false }
        let posResult = AXUIElementSetAttributeValue(main, kAXPositionAttribute as CFString, posVal)
        let sizeResult = AXUIElementSetAttributeValue(main, kAXSizeAttribute as CFString, sizeVal)
        return posResult == .success && sizeResult == .success
    }
}

enum ScreenReader {
    static func capture(pid: pid_t, documentName:String) async throws -> (CGImage, CGRect) {
        let content=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
        guard let window=content.windows.filter({$0.owningApplication?.processID==pid && $0.frame.width>250 && $0.frame.height>200}).first(where:{$0.title == documentName}) else {
            throw NSError(domain:"Coach",code:1,userInfo:[NSLocalizedDescriptionKey:"没有找到练习表格窗口。只捕获这份练习，其他文件不会被读取。"])
        }
        let config=SCStreamConfiguration()
        config.width=Int(window.frame.width*2)
        config.height=Int(window.frame.height*2)
        config.showsCursor=false
        config.ignoreShadowsSingleWindow=true
        let filter=SCContentFilter(desktopIndependentWindow:window)
        let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        return (image,window.frame)
    }
    static func textItems(image:CGImage,frame:CGRect) throws -> [UIItem] {
        let request=VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages=["zh-Hans","en-US"]
        request.usesLanguageCorrection=false
        try VNImageRequestHandler(cgImage:image).perform([request])
        return (request.results ?? []).enumerated().compactMap{index,obs in
            guard let candidate=obs.topCandidates(1).first,candidate.confidence>0.35 else{return nil}
            let b=obs.boundingBox
            let rect=CGRect(x:frame.minX+b.minX*frame.width,y:frame.minY+(1-b.maxY)*frame.height,width:b.width*frame.width,height:b.height*frame.height)
            return UIItem(id:"ocr-\(index)",role:"文字",title:candidate.string,detail:"本地文字识别",value:"",rect:rect,enabled:true,selected:false,source:"画面文字")
        }
    }
}

enum CoordinateSpace {
    static func appKit(_ rect: CGRect) -> CGRect {
        let top=NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height)
    }
    static func quartz(_ appKitRect: CGRect) -> CGRect {
        let top=NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x:appKitRect.minX,y:top-appKitRect.maxY,width:appKitRect.width,height:appKitRect.height)
    }
}
