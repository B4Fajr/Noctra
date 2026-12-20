import AppKit
import ApplicationServices
import Darwin
import Foundation

struct Row: Codable, Equatable {
    let id: String
    let kind: String
    let selected: Bool
}
func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(el,name as CFString,&value) == .success ? value : nil
}
func string(_ el: AXUIElement,_ key: String) -> String { attr(el,key) as? String ?? "" }
func enabledAction(_ el: AXUIElement, _ action: String) -> Bool {
    var names: CFArray?
    return AXUIElementCopyActionNames(el,&names) == .success && (names as? [String])?.contains(action) == true
}
func press(_ el: AXUIElement) -> Bool {
    enabledAction(el,"AXPress") && AXUIElementPerformAction(el,kAXPressAction as CFString) == .success
}
func walk(_ root: AXUIElement,_ maxDepth: Int = 7) -> [AXUIElement] {
    var found: [AXUIElement]=[]
    func visit(_ el: AXUIElement,_ depth: Int) {
        if found.count >= 400 || depth > maxDepth || found.contains(where:{CFEqual($0,el)}) { return }
        found.append(el)
        for key in ["AXChildren","AXWindows","AXMenuBar","AXExtrasMenuBar"] {
            if let list=attr(el,key) as? [AXUIElement] { for child in list { visit(child,depth+1) } }
            else if let val=attr(el,key), CFGetTypeID(val)==AXUIElementGetTypeID() {
                visit(unsafeDowncast(val,to:AXUIElement.self),depth+1)
            }
        }
    }
    visit(root,0)
    return found
}
func rows(_ nodes: [AXUIElement]) -> [(Row,AXUIElement)] {
    var results:[(Row,AXUIElement)]=[]
    var section: String?
    for el in nodes {
        let id=string(el,"AXIdentifier"), desc=string(el,"AXDescription")
        let role=string(el,"AXRole")
        let labels = [string(el,"AXTitle"),desc,string(el,"AXValue")].map {
            $0.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        }
        if ["AXHeading","AXStaticText","AXDisclosureTriangle","AXButton"].contains(role) {
            if labels.contains("personal hotspot") { section="hotspot" }
            else if labels.contains("known network") || labels.contains("known networks") { section="wifi" }
            else if labels.contains("other network") || labels.contains("other networks") { section=nil }
        }
        guard id.hasPrefix("wifi-network-"), enabledAction(el,"AXPress"),
              let state=attr(el,"AXValue") else { continue }
        let selected=(state as? NSNumber)?.boolValue ?? ["on","1"].contains((state as? String ?? "").lowercased())
        let type: String
        if section=="hotspot" || desc.range(of:", Personal Hotspot,",options:.caseInsensitive) != nil { type="hotspot" }
        else if section=="wifi" { type="wifi" }
        else { continue }
        if !results.contains(where:{$0.0.id==id}) { results.append((Row(id:id,kind:type,selected:selected),el)) }
    }
    return results
}
func menu(_ app: AXUIElement) -> [(Row,AXUIElement)] {
    var tree=walk(app)
    if tree.contains(where:{string($0,"AXIdentifier") == "wifi-header"}) && !rows(tree).isEmpty { return rows(tree) }
    // Never press a generic Wi-Fi toggle. Open only the dedicated menu-bar item.
    let ids = ["com.apple.menuextra.wifi", "com.apple.controlcenter.wifi", "com.apple.controlcenter.wifi.statusitem"]
    let menuItems=tree.filter { ids.contains(string($0,"AXIdentifier").lowercased()) && enabledAction($0,"AXPress") }
    var opened=false
    // Newer macOS separates the status item from the network list.
    if let agent=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.MenuBarAgent").first {
        let bar=AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(bar,0.35)
        if let icon=walk(bar).first(where:{string($0,"AXIdentifier")=="com.apple.menuextra.wifi" && enabledAction($0,"AXPress")}) {
            opened=press(icon)
        }
    }
    if !opened, menuItems.count == 1, let item=menuItems.first { opened=press(item) }
    if !opened {
        let ccIDs = ["com.apple.menuextra.controlcenter","com.apple.controlcenter","com.apple.controlcenter.statusitem"]
        let ccItems=tree.filter {
            ccIDs.contains(string($0,"AXIdentifier").lowercased()) &&
            ["AXMenuBarItem","AXMenuExtra","AXButton"].contains(string($0,"AXRole")) &&
            enabledAction($0,"AXPress")
        }
        if ccItems.count==1, let cc=ccItems.first { opened=press(cc) }
    }
    var openedDetails=false
    for _ in 0..<16 {
        if !opened && !openedDetails && !tree.contains(where:{
            ["wifi","wifi-header","wifi-module"].contains(string($0,"AXIdentifier").lowercased())
        }) { break }
        Thread.sleep(forTimeInterval:0.12)
        tree=walk(app)
        let observed=rows(tree)
        if !observed.isEmpty { return observed }
        if !openedDetails {
            let expanders = tree.filter { el in
                let name=string(el,"AXDescription").replacingOccurrences(of:"‑",with:"-").lowercased()
                let id=string(el,"AXIdentifier").lowercased()
                return ["wifi","wifi-header","wifi-module"].contains(id) || name=="wi-fi"
            }
            for el in expanders {
                var names: CFArray?
                if AXUIElementCopyActionNames(el,&names) == .success,
                   let action=(names as? [String])?.first(where:{
                       ["show details","axshowdetails"].contains($0.lowercased())
                   }), AXUIElementPerformAction(el,action as CFString) == .success {
                    openedDetails=true
                    break
                }
            }
        }
    }
    return []
}

func chooseNetwork(_ list:[Row],previous:String?)->(String?,String?){
    let selected=list.filter{$0.selected}
    guard selected.count==1,let current=selected.first else{return(nil,nil)}
    let toPhone=current.kind=="wifi"
    let options=list.filter{$0.kind==(toPhone ? "hotspot":"wifi")}
    let old=toPhone ? current.id:nil
    if !toPhone,let previous,options.contains(where:{$0.id==previous}) {return (previous,nil)}
    if options.count==1{return(options[0].id,old)}
    guard !options.isEmpty else{return(nil,nil)}
    let pick=DispatchQueue.main.sync { @MainActor () -> String? in
        let a=NSAlert();a.messageText=toPhone ? "Choose a hotspot":"Choose Wi-Fi"
        let picker=NSPopUpButton(frame:NSRect(x:0,y:0,width:265,height:27))
        picker.addItems(withTitles:options.map{String($0.id.dropFirst(13))})
        a.accessoryView=picker;a.addButton(withTitle:"Connect");a.addButton(withTitle:"Cancel")
        NSApp.activate(ignoringOtherApps:true)
        guard a.runModal() == .alertFirstButtonReturn,options.indices.contains(picker.indexOfSelectedItem) else{return nil}
        return options[picker.indexOfSelectedItem].id
    }
    return(pick,old)
}
func switchWiFi(_ previous:String?)->(String,String?){
    guard AXIsProcessTrusted(), let cc=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.controlcenter").first else{return ("Allow Accessibility",nil)}
    let root=AXUIElementCreateApplication(cc.processIdentifier)
    AXUIElementSetMessagingTimeout(root,0.35)
    // Retry discovery, never the toggle. A delayed response must not reverse direction.
    func scan(_ seconds:Double, target:String? = nil)->[(Row,AXUIElement)] {
        let deadline=ProcessInfo.processInfo.systemUptime+seconds
        var nextOpen=0.0
        var stable=0
        var last=[Row]()
        repeat {
            var list=rows(walk(root))
            let now=ProcessInfo.processInfo.systemUptime
            if list.isEmpty && now>=nextOpen {
                list=menu(root)
                nextOpen=ProcessInfo.processInfo.systemUptime+2
            }
            let state=list.map{$0.0}
            if let target {
                if state.contains(where:{$0.id==target && $0.selected}) {return list}
            } else if state.filter({$0.selected}).count==1 && state.contains(where:{$0.kind=="wifi"}) && state.contains(where:{$0.kind=="hotspot"}) {
                stable = state==last ? stable+1:0
                if stable>=2 {return list}
            } else {stable=0}
            last=state
            Thread.sleep(forTimeInterval:0.45)
        } while ProcessInfo.processInfo.systemUptime<deadline
        return []
    }
    let list=scan(14)
    guard let source=list.first(where:{$0.0.selected})?.0 else{return ("Network unavailable",nil)}
    let (choice,old)=chooseNetwork(list.map{$0.0},previous:previous)
    guard let target=choice else{return ("Cancelled",nil)}
    let success=(old==nil ? "Wi-Fi":"Hotspot",old)
    var fresh=rows(walk(root))
    if fresh.isEmpty {fresh=scan(6)}
    if fresh.contains(where:{$0.0.id==target && $0.0.selected}) {return success}
    guard fresh.contains(where:{$0.0.id==source.id && $0.0.selected}),
          let item=fresh.first(where:{$0.0.id==target && !$0.0.selected}),
          string(item.1,"AXIdentifier")==target else{return ("Network unavailable",nil)}
    // AXPress may time out even after macOS has accepted the request.
    _=press(item.1)
    if !scan(35,target:target).isEmpty {return success}
    return ("Switch unconfirmed",old)
}
