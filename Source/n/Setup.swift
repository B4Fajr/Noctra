import AppKit

@MainActor enum Setup {

    static func prompt(_ title:String,_ detail:String,_ button:String?=nil)->Bool {
        let a=NSAlert()
        a.messageText=title
        a.informativeText=detail
        a.addButton(withTitle:button ?? "OK")
        if button != nil {a.addButton(withTitle:"Not Now")}
        NSApp.activate(ignoringOtherApps:true)
        return a.runModal() == .alertFirstButtonReturn
    }
    static func installIfNeeded()->Bool{
        let source=Bundle.main.bundleURL
        guard source.path.hasPrefix("/Volumes/") || source.path.contains("/AppTranslocation/") else{return false}
        guard prompt("Install Noctra in Applications","Use the installed copy so macOS can remember your Wi-Fi permissions.","Install & Open") else{return false}
        let dest=URL(fileURLWithPath:"/Applications/Noctra.app")
        do{
            if fm.fileExists(atPath:dest.path){
                _=prompt("Noctra is already installed","Quit the older copy, drag Noctra to Applications and choose Replace. Open it from Applications.")
                NSWorkspace.shared.activateFileViewerSelecting([source])
                NSApp.terminate(nil)
                return true
            }
            try fm.copyItem(at:source,to:dest)
            let options=NSWorkspace.OpenConfiguration()
            options.createsNewApplicationInstance=true
            NSWorkspace.shared.openApplication(at:dest,configuration:options){app,error in
                Task{@MainActor in
                    if app != nil { NSApp.terminate(nil) }
                    else {_=prompt("Open Noctra from Applications","The copy is installed. Open it in Finder to finish setup."); NSApp.terminate(nil)}
                }
            }
        }catch{
            _=prompt("Drag Noctra into Applications","Open the installed copy after dragging it to Applications in Finder.")
            NSWorkspace.shared.activateFileViewerSelecting([source])
            NSApp.terminate(nil)
            return true
        }
        return true
    }
    static func canSwitch()->Bool { AXIsProcessTrusted() }
    static func permission(manager:SessionManager){
        manager.settingUp=true
        manager.checkAccess()
        if manager.hotspot && canSwitch(){manager.note="Switching enabled";return}
        let detail="Allow Noctra to control the Wi-Fi menu. If Noctra is already listed, turn its permission off and back on. If needed, remove the old entry and add /Applications/Noctra.app again. Noctra checks automatically."
        guard prompt("Allow hotspot switching",detail,"Open Settings") else{return}
        _=AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}
