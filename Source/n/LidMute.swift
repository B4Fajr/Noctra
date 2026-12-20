import AppKit
import CoreAudio

@MainActor
final class LidMute {
    private let lights = LidLights()
    private let routes = [AudioRoute(input:false),AudioRoute(input:true)]
    private var wake:NSObjectProtocol?
    private let observer=LidObserver()

    func start() {
        observer.onChange={ [weak self] _ in self?.refresh() }
        observer.start()
        wake=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main){[weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        refresh()
    }
    func refresh(){
        guard let closed=LidObserver.readClamshellState() else{return}
        lights.update(closed)
        for route in routes {route.update(closed)}
    }
    func stop(){
        observer.stop()
        if let wake {NSWorkspace.shared.notificationCenter.removeObserver(wake)}
        lights.update(false)
        for route in routes {route.update(false)}
    }
}

@MainActor private final class AudioRoute {
    private var owned=Set<AudioObjectID>()
    private var muteAddress: AudioObjectPropertyAddress
    private let input:Bool
    init(input:Bool){
        self.input=input
        muteAddress=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyMute,mScope:input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput,mElement:kAudioObjectPropertyElementMain)
    }

    private func deviceID()->AudioObjectID? {
        var address=AudioObjectPropertyAddress(mSelector:input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var device:AudioObjectID=0
        var size=UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&address,0,nil,&size,&device)==noErr,device != 0 else{return nil}
        return device
    }
    private func muted(_ device:AudioObjectID)->Bool? {
        var value:UInt32=0
        var size=UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device,&muteAddress,0,nil,&size,&value)==noErr else{return nil}
        return value != 0
    }
    private func set(_ device:AudioObjectID,_ value:Bool)->Bool {
        var flag:UInt32=value ? 1:0
        return AudioObjectSetPropertyData(device,&muteAddress,0,nil,UInt32(MemoryLayout<UInt32>.size),&flag)==noErr
    }
    func update(_ closed:Bool){
        guard closed else{restore();return}
        guard let device=deviceID(),let wasMuted=muted(device) else{return}
        if !wasMuted {
            guard set(device,true) else{return}
            owned.insert(device)
        }
    }
    private func restore(){
        for device in owned where muted(device)==true {_=set(device,false)}
        owned.removeAll()
    }
}
