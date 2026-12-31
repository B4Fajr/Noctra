import AppKit
import SwiftUI

@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    static let autosaveName = "noctra.status"

    let manager: SessionManager
    let model = MenuBarModel()

    private let statusItem: NSStatusItem
    private let editor = TimerDurationViewController()
    private let popover = NSPopover()
    private var host: StatusHostingView?
    private var widthWriter: StatusWidthWriter?
    private var holdTimer: Timer?
    private var startupTick: Timer?
    private var operationGeneration = 0

    init(manager: SessionManager) {
        self.manager = manager
        Self.seedPreferredPositionIfNeeded()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = Self.autosaveName
        statusItem.behavior = [.terminationOnRemoval]
        super.init()

        popover.contentViewController = editor
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        editor.onSet = { [weak self] duration in
            guard let self else { return }
            self.run(duration: duration, retryText: self.editor.text)
        }
        editor.onCancel = { [weak self] in self?.popover.close() }
        installButton()
        sessionChanged()
        observeSession()
    }

    private static func seedPreferredPositionIfNeeded() {
        let defaults = UserDefaults.standard
        let key = "NSStatusItem Preferred Position \(autosaveName)"
        if defaults.object(forKey: key) == nil { defaults.set(40, forKey: key) }
    }

    private func installButton() {
        guard let button = statusItem.button else { return }
        widthWriter = StatusWidthWriter { [statusItem] in statusItem.length = $0 }
        let view = StatusHostingView(rootView: StatusRootView(
            model: model, manager: manager, onWidthChange: { [weak self] in self?.setWidth($0) }
        ))
        view.sizingOptions = [.intrinsicContentSize]
        view.autoresizingMask = [.height]
        view.frame = NSRect(origin: .zero, size: NSSize(width: 0, height: button.bounds.height))
        button.addSubview(view)
        host = view
        setWidth(view.fittingSize.width)

        // Both icon and countdown share AppKit's native action. The hosting
        // view never tries to recognize reconstructed down/up gestures.
        button.target = self
        button.action = #selector(buttonPressed(_:))
        button.sendAction(on: [.leftMouseDown])
        NSEvent.addLocalMonitorForEvents(matching:.rightMouseDown) { [weak self,weak button] event in
            guard let self, let button, event.window === button.window else{return event}
            NSApp.activate(ignoringOtherApps:true)
            DispatchQueue.main.async {self.showMenu()}
            return nil
        }
        (button.cell as? NSButtonCell)?.highlightsBy = []
        button.setAccessibilityLabel("Noctra")
    }

    private func setWidth(_ width: CGFloat) {
        let rounded = max(24, width.rounded(.up))
        if let host, host.frame.width != rounded { host.frame.size.width = rounded }
        widthWriter?.write(rounded)
    }

    private func observeSession() {
        withObservationTracking {
            _ = manager.session
            _ = manager.lidProtected
            _ = manager.powerEnabled
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.sessionChanged()
                self?.observeSession()
            }
        }
    }

    private func sessionChanged() {
        if !manager.isActive { stopHold() }
        if popover.isShown {
            editor.setLimits(defaultDuration: defaultDuration, maximum: manager.config.maxDuration)
        }
        let active = manager.isActive
        let add = NSAccessibilityCustomAction(name: active ? "Add one hour" : "Start a one-hour timer") { [weak self] in
            self?.run(duration: 3600)
            return self != nil
        }
        let end = NSAccessibilityCustomAction(name: "End session") { [weak self] in
            self?.endSession()
            return self != nil
        }
        statusItem.button?.setAccessibilityCustomActions(active ? [add, end] : [add])
        if active && !manager.lidProtected {
            statusItem.button?.toolTip = manager.powerEnabled ? "Wait for lid protection before closing." : "Lid protection off. Right-click to authorize power access."
            return
        }
        statusItem.button?.toolTip = active ? "+ adds one hour. Hold × to end." : "+ starts a one-hour timer."
    }

    @objc private func buttonPressed(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            showMenu()
            return
        }
        guard event?.type == .leftMouseDown else {
            toggleEditor()
            return
        }
        switch actionUnderPointer(in: button, event: event) {
        case .editor: toggleEditor()
        case .addHour: run(duration: 3600)
        case .holdToEnd: beginHold()
        case nil: break
        }
    }

    /// On macOS 27 the status-item relay places mouse events at the middle
    /// of the window. Read the live pointer once to select the control.
    private func actionUnderPointer(in button: NSStatusBarButton, event: NSEvent?) -> StatusQuickAction? {
        guard let window = button.window else { return nil }
        let windowPoint: NSPoint
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27, let event, event.window === window {
            windowPoint = event.locationInWindow
        } else {
            windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        }
        return action(at: windowPoint, in: button)
    }

    private func action(at windowPoint: NSPoint, in button: NSStatusBarButton) -> StatusQuickAction? {
        let point = button.convert(windowPoint, from: nil)
        guard button.bounds.contains(point) else { return nil }
        return StatusQuickAction.at(x: point.x, width: button.bounds.width, sessionActive: manager.isActive)
    }

    private var defaultDuration: TimeInterval? {
        guard !manager.isActive else { return nil }
        let preset = manager.config.defaultPreset
        guard preset.isFinite, preset > 0 else { return nil }
        return SessionMath.clamp(preset, maxDuration: manager.config.maxDuration)
    }

    private func toggleEditor() {
        guard !model.starting else { return }
        stopHold()
        model.iconBounce += 1
        if editor.isViewLoaded, editor.view.window?.isVisible == true {
            popover.close()
        } else {
            showEditor()
        }
    }

    private func showEditor(text: String = "", error: String? = nil) {
        guard let button = statusItem.button else { return }
        editor.prepare(text: text, defaultDuration: defaultDuration, maximum: manager.config.maxDuration, error: error)
        popover.contentSize = editor.view.fittingSize
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverDidShow(_ notification: Notification) {
        editor.focus()
    }

    private func run(duration: TimeInterval, retryText: String? = nil) {
        guard !model.starting else { return }
        stopHold()
        popover.close()
        operationGeneration += 1
        let generation = operationGeneration
        let session = manager.session
        let now = Date()
        let maxDuration = manager.config.maxDuration
        let projected = session.map { SessionMath.extended($0, by: duration, now: now, maxDuration: maxDuration) }
            ?? SessionMath.newSession(now: now, duration: duration, maxDuration: maxDuration)
        model.starting = session == nil
        showProjection(projected, at: now)
        if model.starting { tickProjection(projected) }

        Task { @MainActor in
            if session == nil { await manager.start(duration: duration) }
            else { await manager.extend(by: duration) }
            guard operationGeneration == generation else { return }
            startupTick?.invalidate()
            startupTick = nil
            model.pendingCountdown = nil
            model.starting = false
            if session == nil, !manager.isActive, let error = manager.lastError {
                let value = retryText ?? TimerDurationEntry.label(duration)
                showEditor(text: value, error: error)
            }
        }
    }

    private func showProjection(_ session: Session, at now: Date) {
        let text = SessionMath.formatCountdown(remaining: session.remaining(at: now), shape: session.countdownShape)
        if model.pendingCountdown != text { model.pendingCountdown = text }
    }

    private func tickProjection(_ session: Session) {
        let timer = Timer(fire: SessionMath.nextSecondBoundary(after: Date()), interval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.showProjection(session, at: Date()) }
        }
        timer.tolerance = 0.1
        startupTick = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func beginHold() {
        guard manager.isActive, holdTimer == nil, model.endProgress < 1, NSEvent.pressedMouseButtons & 1 != 0 else { return }
        popover.close()
        let started = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHold(started: started) }
        }
        holdTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateHold(started: TimeInterval) {
        guard let session = manager.session, NSEvent.pressedMouseButtons & 1 != 0,
              let button = statusItem.button, let window = button.window,
              action(at: window.convertPoint(fromScreen: NSEvent.mouseLocation), in: button) == .holdToEnd else {
            stopHold()
            return
        }
        let progress = StatusQuickAction.progress(elapsed: ProcessInfo.processInfo.systemUptime - started)
        model.endProgress = progress
        if progress == 1 {
            holdTimer?.invalidate()
            holdTimer = nil
            // Let the completed ring draw before the countdown disappears.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self, manager.session?.startedAt == session.startedAt else { return }
                endSession()
            }
        }
    }

    private func stopHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        model.endProgress = 0
    }

    private func showMenu() {
        guard let button = statusItem.button else { return }
        stopHold()
        popover.close()
        let m = NSMenu()
        func add(_ title:String,_ action:Selector?,_ state:Bool=false) {
            let i=m.addItem(withTitle:title,action:action,keyEquivalent:"")
            i.target=self
            if state {i.state = .on}
        }
        let protection = manager.lidProtected ? "Lid protection on" : "Lid protection off"
        add("Noctra  ·  " + (manager.isActive ? protection : manager.note),nil)
        if manager.isActive { add("End timer",#selector(endSession)) }
        add("When plugged in · " + (manager.auto ? "\(manager.hours)h" : "Off") + "…",#selector(charge),manager.auto)
        add("Launch at login",#selector(login),SMAppService.mainApp.status == .enabled)
        add("Low Power with lid closed",#selector(lid),manager.lowLid)
        if !manager.powerEnabled { add("Authorize power access…",#selector(power)) }
        m.addItem(.separator())
        add("Cleanup Settings…",#selector(cleanup))
        let switching=manager.busy || manager.phase=="pending"
        manager.checkAccess()
        let ready=Setup.canSwitch()
        add(switching ? "Switching…" : ready ? "Switch Wi-Fi / Hotspot" : "Allow Wi-Fi / Hotspot Access…",switching ? nil:#selector(network))
        if manager.hotspot || manager.settingUp {
            add("Turn Off Hotspot Switching",switching ? nil:#selector(hotspotSetup))
        }
        add(manager.relay.connected ? "Relay connected" : "Relay offline",nil)
        m.addItem(.separator())
        add("Check for Updates…",#selector(checkUpdates))
        add("Check for updates once a day",#selector(dailyUpdates),Updates.daily)
        m.addItem(.separator())
        add("Quit Noctra",#selector(quit))
        m.popUp(positioning:nil,at:NSPoint(x:0,y:-4),in:button)
    }
    @objc func checkUpdates(){DispatchQueue.main.async{Updates.check(manual:true)}}
    @objc func dailyUpdates(){Updates.toggle()}
    @objc func quit(){ NSApp.terminate(nil) }
    @objc func charge(){ manager.chargeDialog() }
    @objc func login(){
        do { if SMAppService.mainApp.status == .enabled {try SMAppService.mainApp.unregister()} else {try SMAppService.mainApp.register()} }
        catch {manager.note="Check Login Items"}
    }
    @objc func power(){ manager.power() }
    @objc func lid(){manager.lowLid.toggle();manager.updateLid()}
    @objc func cleanup(){ DispatchQueue.main.async { Cleanup.show() } }
    @objc func hotspotSetup(){
        if manager.hotspot || manager.settingUp {

            manager.settingUp=false
            manager.hotspot=false
            manager.note="Ready"
        } else { DispatchQueue.main.async { Setup.permission(manager:self.manager) } }
    }
    @objc func network(){ DispatchQueue.main.async {
        guard Setup.canSwitch() else {Setup.permission(manager:self.manager);return}
        self.manager.hotspot=true
        self.manager.network()
    } }
    @objc func endSession(){ stopHold(); manager.stop() }
}
import ServiceManagement
final class StatusHostingView: NSHostingView<StatusRootView> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
