import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import Observation

let prefs = UserDefaults.standard
let fm = FileManager.default
let support = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Noctra")
func battery() -> (Int,Bool,charging:Bool) {
    let info=IOPSCopyPowerSourcesInfo().takeRetainedValue()
    guard let source=(IOPSCopyPowerSourcesList(info).takeRetainedValue() as NSArray).firstObject,
          let d=IOPSGetPowerSourceDescription(info,source as AnyObject)?.takeUnretainedValue() as? [String:Any] else{return (-1,false,false)}
    return (d["Current Capacity"] as? Int ?? -1,d["Power Source State"] as? String == "AC Power",d["Is Charging"] as? Bool ?? false)
}
@MainActor @Observable final class SessionManager {
    let config=(maxDuration:2592000.0,defaultPreset:3600.0)
    var session:Session?
    var isActive:Bool {session != nil}
    var lastError:String?
    var countdownText=""
    var note="Ready"
    var auto=prefs.bool(forKey:"auto") {didSet{prefs.set(auto,forKey:"auto")}}
    var hours=max(1,min(720,prefs.object(forKey:"hours") as? Int ?? 13)) {didSet{prefs.set(hours,forKey:"hours")}}
    var lowLid=prefs.object(forKey:"lowLid") as? Bool ?? true {didSet{prefs.set(lowLid,forKey:"lowLid")}}
    let relay=Relay()
    var hotspot=prefs.bool(forKey:"hotspotOptIn") {didSet{prefs.set(hotspot,forKey:"hotspotOptIn")}}
    var settingUp=prefs.bool(forKey:"awaitHotspot") {didSet{prefs.set(settingUp,forKey:"awaitHotspot")}}
    var phase=""
    var previous=prefs.string(forKey:"previous")

    var busy=false
    var kind=prefs.string(forKey:"kind") ?? "Wi-Fi"
    let display=TimerDisplay()
    var assertion:IOPMAssertionID=0
    var previousAC=battery().1
    var stats=battery()
    var ticks=0
    var channel:PowerChannel?
    var lidProtected=false
    var powerEnabled=false
    func start(duration:Double) async {begin(duration)}
    func begin(_ duration:Double,charger:Bool=false){
        if charger && isActive {return}
        if let s=session {session=SessionMath.extended(s,by:duration,now:Date(),maxDuration:config.maxDuration)}
        else {
            guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,IOPMAssertionLevel(kIOPMAssertionLevelOn),"Noctra timer" as CFString,&assertion)==kIOReturnSuccess else {lastError="Sleep assertion failed";note=lastError!;return}
            session=SessionMath.newSession(now:Date(),duration:duration,maxDuration:config.maxDuration,trigger:charger ? .charger:nil)
        }
        flag("sleepClosed",false)
        lastError=nil
        note="Timer running"
        clock()
        updateLid()
    }
    func extend(by amount:Double) async {begin(amount)}
    func stop(){
        display.update(active:false)
        if assertion != 0 {IOPMAssertionRelease(assertion);assertion=0}
        session=nil
        lidProtected=false
        countdownText=""
        flag("awake",false)
        note="Ready"
        updateLid()
    }
    func clock(){
        guard let s=session else{return}
        let left=s.remaining(at:Date())
        if left<=0 || ProcessInfo.processInfo.thermalState.rawValue >= 2 || (!stats.1 && (0...10).contains(stats.0)) {
            let sleepClosed = LidObserver.readClamshellState() == true
            stop()
            if sleepClosed && powerEnabled {flag("sleepClosed",true)}
            return
        }
        display.update(active:true)
        let t=SessionMath.formatCountdown(remaining:left,shape:s.countdownShape)
        if t != countdownText { countdownText=t }
        if powerEnabled && !has("awake"){flag("heartbeat",true);flag("awake",true)}
        // Idle assertions alone do not prevent clamshell sleep.
        lidProtected = powerEnabled && has("run") && !has("waiting") && LidObserver.sleepDisabled
    }
    var missedChecks=0
    func checkHelper(){
        guard powerEnabled else{return}
        if has("probe"){missedChecks += 1}else{missedChecks=0}
        if !has("run") || missedChecks >= 2 {
            disconnectPower()
            note="Lid protection off · Authorize power access"
            return
        }
        flag("probe",true)
    }
    func tick(){
        ticks += 1
        if settingUp && ticks%3==0 {checkAccess()}
        if ticks%60==1 {Updates.check()}
        if ticks%5==0 {
            checkHelper()
            stats=battery()
            if auto && !previousAC && stats.1 && !isActive {begin(Double(hours)*3600,charger:true)}

            previousAC=stats.1
            if powerEnabled && isActive {flag("heartbeat",true)}
        }
        clock()
        if ticks%3==0 && powerEnabled {updateLid()}
    }
    func updateLid(){
        guard powerEnabled else{return}
        if (lowLid && isActive) != has("auto") {flag("auto",lowLid && isActive)}
    }
    func chargeDialog(){
        let a=NSAlert()
        a.messageText="When plugged in"
        a.informativeText="Start a timer for this many hours (1–720). Unplugging keeps the timer running. Plugging in leaves any current timer unchanged."
        let field=NSTextField(string:String(hours))
        field.frame=NSRect(x:0,y:0,width:240,height:26)
        a.accessoryView=field
        a.addButton(withTitle:"Save");a.addButton(withTitle:"Turn Off");a.addButton(withTitle:"Cancel")
        NSApp.activate(ignoringOtherApps:true)
        a.window.initialFirstResponder=field
        let answer=a.runModal()
        if answer == .alertSecondButtonReturn {auto=false}
        if answer == .alertFirstButtonReturn {
            guard let n=Int(field.stringValue),(1...720).contains(n) else {note="Use 1–720 hours";NSSound.beep();return}
            hours=n;auto=true
        }
    }
    func has(_ name:String)->Bool{channel?.has(name) == true}
    func flag(_ name:String,_ on:Bool){channel?.set(name,on)}
    func disconnectPower(){
        powerEnabled=false
        lidProtected=false
        channel?.close()
        channel=nil
    }
    func power(){
        guard channel == nil else{return}
        guard let requested=try? PowerChannel(in:support) else {
            note="Cannot set up power controls"
            return
        }
        channel=requested
        missedChecks=0
        let script = """
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        cd \(requested.quotedPath) || exit 1
        owned=0
        eco=0
        manual=0
        revertEco() { if [ "$eco" = 1 ]; then /usr/bin/pmset -a lowpowermode 0 && eco=0; fi; }
        restore() { if [ "$owned" = 1 ]; then /usr/bin/pmset -a disablesleep 0 && owned=0; fi; }
        trap 'restore; revertEco' EXIT
        trap 'exit 0' TERM INT HUP
        rm -f waiting
        while [ -f run ] && kill -0 \(getpid()); do
          if [ -f awake ] && [ $(( $(date +%s) - $(stat -f %m heartbeat || echo 0) )) -lt 35 ]; then
            if /usr/bin/pmset -g | grep -Eq 'SleepDisabled[[:space:]]+0'; then
              /usr/bin/pmset -a disablesleep 1 && owned=1 || exit 1
            fi
            if [ -f auto ] && /usr/sbin/ioreg -r -k AppleClamshellState -d 4 | grep -q 'AppleClamshellState.*= Yes'; then
              if [ "$manual" = 0 ] && [ "$eco" = 0 ] && /usr/bin/pmset -g custom | awk '/lowpowermode/ {n++; sum+=$2} END {exit !(n>0 && sum==0)}'; then
                /usr/bin/pmset -a lowpowermode 1 && eco=1
              fi
            else revertEco; manual=0; fi
          else
            restore; revertEco; manual=0
            if [ -f sleepClosed ] && [ "$owned" = 0 ]; then
              rm -f sleepClosed
              if [ ! -f awake ] && [ -f run ] && /usr/sbin/ioreg -r -k AppleClamshellState -d 4 | grep -q 'AppleClamshellState.*= Yes' && /usr/bin/pmset -g | grep -Eq 'SleepDisabled[[:space:]]+0'; then
                /usr/bin/pmset sleepnow
              fi
            fi
          fi
          if [ -f low ]; then manual=1; eco=0; /usr/bin/pmset -a lowpowermode 1; rm -f low; fi
          if [ -f normal ]; then manual=1; eco=0; /usr/bin/pmset -a lowpowermode 0; rm -f normal; fi
          rm -f probe
          sleep 1
        done
        """
        let cmd="(\n"+script+"\n) </dev/null >/dev/null 2>&1 &"
        let escaped=cmd.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"").replacingOccurrences(of:"\n",with:"\" & linefeed & \"")
        var error:NSDictionary?
        let reply=NSAppleScript(source:"do shell script (\""+escaped+"\") with prompt \"Allow Noctra to keep timers running with the lid closed and control Low Power Mode until you quit.\" with administrator privileges")?.executeAndReturnError(&error)
        powerEnabled=reply != nil && error==nil
        guard powerEnabled else {
            disconnectPower()
            note="Power setup cancelled"
            return
        }
        note="Power controls on"
        // The timer may have ended while the authorization dialog was open.
        stats=battery()
        clock()
        updateLid()
        DispatchQueue.main.asyncAfter(deadline:.now()+3){
            guard self.channel?.directory == requested.directory, self.has("waiting") else{return}
            self.disconnectPower()
            self.note="Power helper unavailable"
        }
    }
    func checkAccess(){
        let trusted=Setup.canSwitch()
        if trusted && settingUp {hotspot=true;settingUp=false}
        let status = trusted ? "authorized" : "permission required"
        if prefs.string(forKey:"hotspotAccess") != status {prefs.set(status,forKey:"hotspotAccess")}
    }
    func network(remote:Bool=false){
        guard hotspot, !busy, remote || phase != "pending" else{return}

        guard Setup.canSwitch() else {
            note="Check hotspot access";phase="failed"
            if !remote {Setup.permission(manager:self)}
            return
        }
        phase="pending";busy=true;note="Switching…"
        DispatchQueue.global().async { [previous] in
            let result=switchWiFi(previous)
            DispatchQueue.main.async {
                self.busy=false;self.note=result.0
                if let old=result.1 {self.previous=old;prefs.set(old,forKey:"previous")}
                if ["Wi-Fi","Hotspot"].contains(result.0){
                    self.kind=result.0;prefs.set(result.0,forKey:"kind");self.phase="requested-done"
                } else {
                    self.phase="failed"
                    if result.0=="Allow Accessibility" {self.note="Check hotspot access";if !remote {Setup.permission(manager:self)}}
                    else if !remote && result.0 != "Cancelled" {
                        let why=result.0=="Switch unconfirmed" ? "The Mac did not confirm a new network. Check the selected network in the Wi-Fi menu." : "Make sure Wi-Fi is visible in the menu bar and your iPhone’s Personal Hotspot or a known Wi-Fi network is available."
                        if result.0=="Switch unconfirmed" {_=Setup.prompt("Check the Wi-Fi menu",why)}
                        else if Setup.prompt(result.0,why,"Try Again"){self.network()}
                    }
                }
            }
        }
    }
    func perform(_ action:String) async ->Bool{
        clock()
        switch action {
        case "status":return true
        case "add":
            let before=session?.endsAt ?? Date.distantPast
            begin(3600);return (session?.endsAt ?? Date.distantPast)>before
        case "subtract":
            if let s=session {session=SessionMath.shortened(s,by:3600,now:Date());clock()}
        case "power":
            guard powerEnabled else{return false}
            let old=ProcessInfo.processInfo.isLowPowerModeEnabled
            flag(old ? "normal":"low",true)
            for _ in 0..<24 {
                try? await Task.sleep(for:.milliseconds(200))
                if ProcessInfo.processInfo.isLowPowerModeEnabled != old {return true}
            }
            return false
        case "toggle-network":
            checkAccess()
            guard hotspot else{return false}
            if busy || phase=="pending" {return true}
            guard Setup.canSwitch() else {note="Check hotspot access";return false}
            phase="pending"
            DispatchQueue.main.asyncAfter(deadline:.now()+0.7){self.network(remote:true)}
        case "focus":
            return Cleanup.perform()
        default:return false
        }
        return true
    }
}
@MainActor final class Delegate:NSObject, NSApplicationDelegate {
    let m=SessionManager()
    let lidMute=LidMute()
    var ui:StatusItemController?
    func applicationDidFinishLaunching(_ notification:Notification){
        if Setup.installIfNeeded(){return}
        lidMute.start()
        m.checkAccess()
        ui=StatusItemController(manager:m)
        m.relay.start(m)
        let resume=support.appendingPathComponent("resume")
        if let str=try? String(contentsOf:resume,encoding:.utf8),let t=Double(str){
            try? fm.removeItem(at:resume)
            let left=t-Date().timeIntervalSince1970
            if left>0 {m.begin(left)}
        }
        DispatchQueue.main.async {self.m.power()}
        let timer=Timer(timeInterval:1,repeats:true){[weak self] _ in MainActor.assumeIsolated{self?.m.tick();self?.lidMute.refresh()}}
        timer.tolerance=0.2
        RunLoop.main.add(timer,forMode:.common)
    }
    func applicationWillTerminate(_ notification:Notification){
        lidMute.stop()
        m.stop()
        m.disconnectPower()
    }
}
let app=NSApplication.shared
let delegate=Delegate()
app.delegate=delegate
app.setActivationPolicy(.accessory)
app.run()
