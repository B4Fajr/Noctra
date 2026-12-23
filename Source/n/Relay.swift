import Foundation
@MainActor final class Relay {
    var connected=false
    var seen=[String]()
    var pingPending=false
    var socket:URLSessionWebSocketTask?
    func start(_ m:SessionManager){
        guard let data=try? Data(contentsOf:support.appendingPathComponent("mac.json")),
              let cfg=try? JSONDecoder().decode([String:String].self,from:data),
              let token=cfg["token"],let origin=cfg["origin"],var url=URLComponents(string:origin),url.scheme=="https" else{return}
        url.scheme="wss";url.path="/mac"
        guard let endpoint=url.url else{return}
        var req=URLRequest(url:endpoint,timeoutInterval:15)
        req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        Task {
            var pause=1
            while !Task.isCancelled {
                let ws=URLSession.shared.webSocketTask(with:req)
                ws.maximumMessageSize=2048;socket=ws;pingPending=false;ws.resume()
                let heartbeat=Task {
                    while !Task.isCancelled {
                        if self.pingPending {ws.cancel(with:.goingAway,reason:nil);break}
                        self.pingPending=true
                        ws.sendPing {error in
                            if error != nil {ws.cancel(with:.goingAway,reason:nil)}
                            else {Task { @MainActor in if self.socket===ws {self.pingPending=false;self.connected=true} }}
                        }
                        try? await Task.sleep(for:.seconds(20))
                    }
                }
                do {
                    while true {
                        let msg=try await ws.receive()
                        connected=true;pause=1
                        guard case let .string(txt)=msg,let p=try? JSONDecoder().decode([String:String].self,from:Data(txt.utf8)),let id=p["id"],UUID(uuidString:id) != nil,let action=p["action"],!seen.contains(id) else{continue}
                        seen.append(id);if seen.count>128{seen.removeFirst()}
                        let ok=await m.perform(action)
                        let power=battery()
                        var reply:[String:Any]=["id":id,"ok":ok,"active":m.isActive,"batteryPercent":power.0,"isCharging":power.charging,"networkKind":m.kind=="Hotspot" ? "hotspot":"wifi","hotspotPhase":m.phase,"observedAt":Int(Date().timeIntervalSince1970*1000)]
                        if m.powerEnabled {reply["lowPower"]=ProcessInfo.processInfo.isLowPowerModeEnabled}
                        if let end=m.session?.endsAt {reply["endsAt"]=ISO8601DateFormatter().string(from:end)}
                        let data=try JSONSerialization.data(withJSONObject:reply)
                        try await ws.send(.string(String(decoding:data,as:UTF8.self)))
                    }
                } catch {}
                heartbeat.cancel();socket=nil;connected=false;ws.cancel(with:.goingAway,reason:nil)
                try? await Task.sleep(for:.seconds(pause));pause=min(15,pause*2)
            }
        }
    }
}
