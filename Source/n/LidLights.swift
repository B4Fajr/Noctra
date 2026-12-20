import AppKit

@MainActor final class LidLights {
    private var saved: [String:Float] = [:]
    private let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private let keyboard: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {return nil}
        return type.init()
    }()

    private func apply(_ key:String, _ closed:Bool, _ level:Float, _ write:(Float)->Bool) {
        guard (0...1).contains(level) else{return}
        if closed {
            if level > 0, write(0), saved[key] == nil {saved[key] = level}
        } else if let value = saved[key], write(value) {saved[key] = nil}
    }

    func update(_ closed:Bool) {
        guard closed || !saved.isEmpty else{return}
        if let ds, let get = dlsym(ds,"DisplayServicesGetBrightness"),
           let set = dlsym(ds,"DisplayServicesSetBrightness") {
            let read = unsafeBitCast(get,to:(@convention(c)(UInt32,UnsafeMutablePointer<Float>)->Int32).self)
            let write = unsafeBitCast(set,to:(@convention(c)(UInt32,Float)->Int32).self)
            var ids = [UInt32](repeating:0,count:16), count:UInt32 = 0
            if CGGetOnlineDisplayList(16,&ids,&count) == .success {
                for id in ids.prefix(Int(count)) where CGDisplayIsBuiltin(id) != 0 {
                    var level:Float = 0
                    if read(id,&level) == 0 {apply("screen",closed,level){write(id,$0) == 0}}
                }
            }
        }
        let list = NSSelectorFromString("copyKeyboardBacklightIDs")
        let builtin = NSSelectorFromString("isKeyboardBuiltIn:")
        let get = NSSelectorFromString("brightnessForKeyboard:")
        let set = NSSelectorFromString("setBrightness:forKeyboard:")
        guard let k = keyboard, [list,builtin,get,set].allSatisfy({k.responds(to:$0)}),
              let ids = k.perform(list)?.takeRetainedValue() as? [NSNumber] else{return}
        let internalOnly = unsafeBitCast(k.method(for:builtin)!,to:(@convention(c)(NSObject,Selector,UInt64)->Bool).self)
        let read = unsafeBitCast(k.method(for:get)!,to:(@convention(c)(NSObject,Selector,UInt64)->Float).self)
        let write = unsafeBitCast(k.method(for:set)!,to:(@convention(c)(NSObject,Selector,Float,UInt64)->Bool).self)
        for id in ids.map({$0.uint64Value}) where internalOnly(k,builtin,id) {
            apply("keyboard-\(id)",closed,read(k,get,id)){write(k,set,$0,id)}
        }
    }
}
