import AppKit

@MainActor enum Cleanup {
    static let key="keepDuringCleanup"
    static let protected:Set<String>=["com.apple.finder","app.noctra.mac","com.apple.systempreferences"]
    static var saved:Set<String> {Set(UserDefaults.standard.stringArray(forKey:key) ?? [])}
    static func identifier(_ app:NSRunningApplication)->String? {
        app.bundleIdentifier ?? app.bundleURL?.standardizedFileURL.path ?? app.executableURL?.standardizedFileURL.path
    }
    static func running()->[(String,NSRunningApplication)] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular,!app.isTerminated,let id=identifier(app) else{return nil}
            return (id,app)
        }
    }
    static func merged(_ prior:Set<String>, visible:Set<String>, selected:Set<String>)->Set<String> {
        prior.subtracting(visible).union(selected.intersection(visible))
    }
    static func targets(_ apps:[(String,NSRunningApplication)],keep:Set<String>)->[NSRunningApplication] {
        apps.filter{ !protected.contains($0.0) && !keep.contains($0.0) }.map{$0.1}
    }
    static func perform()->Bool{
        let apps=targets(running(),keep:saved)
        var accepted=true
        for app in apps where !app.isTerminated {if !app.terminate(){accepted=false}}
        return accepted
    }
    static func show(){
        let alert=NSAlert()
        alert.messageText="Keep Open During Cleanup"
        alert.informativeText="Check the apps you want to keep open. Only running apps are shown. Your choices are saved for future cleanups."
        alert.addButton(withTitle:"Save")
        alert.addButton(withTitle:"Cancel")
        let prior=saved
        var checks=[String:NSButton]()
        let items=running().sorted{($0.1.localizedName ?? $0.0).localizedCaseInsensitiveCompare($1.1.localizedName ?? $1.0) == .orderedAscending}
        let doc=NSStackView()
        doc.orientation = .vertical
        doc.alignment = .leading
        doc.spacing=6
        doc.edgeInsets=NSEdgeInsets(top:7,left:8,bottom:7,right:8)
        for (id,app) in items where checks[id]==nil {
            let locked=protected.contains(id)
            let b=NSButton(checkboxWithTitle:app.localizedName ?? id,target:nil,action:nil)
            b.state=locked || prior.contains(id) ? .on:.off
            b.isEnabled = !locked
            b.toolTip=locked ? "Always kept open":app.bundleURL?.path
            b.lineBreakMode = .byTruncatingTail
            b.widthAnchor.constraint(equalToConstant:248).isActive=true
            let icon=NSImageView()
            icon.image=app.icon
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.widthAnchor.constraint(equalToConstant:22).isActive=true
            icon.heightAnchor.constraint(equalToConstant:22).isActive=true
            let row=NSStackView(views:[icon,b]);row.alignment = .centerY
            doc.addArrangedSubview(row)
            checks[id]=b
        }
        let height=max(40,doc.fittingSize.height)
        doc.frame=NSRect(x:0,y:0,width:306,height:height)
        let scroll=NSScrollView(frame:NSRect(x:0,y:0,width:326,height:min(height+2,276)))
        scroll.hasVerticalScroller=true
        scroll.autohidesScrollers=true
        scroll.drawsBackground=false
        scroll.borderType = .bezelBorder
        scroll.documentView=doc
        doc.scrollToVisible(NSRect(x:0,y:doc.isFlipped ? 0:height-1,width:1,height:1))
        alert.accessoryView=scroll
        NSApp.activate(ignoringOtherApps:true)
        guard alert.runModal() == .alertFirstButtonReturn else{return}
        let selected=Set(checks.compactMap{ $0.value.state == .on ? $0.key:nil }).subtracting(protected)
        UserDefaults.standard.set(merged(prior,visible:Set(checks.keys),selected:selected).sorted(),forKey:key)
    }
}
