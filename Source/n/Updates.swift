import AppKit
import CryptoKit

struct Release:Decodable {
    struct Asset:Decodable { let name:String;let digest:String? }
    let tag_name:String,body:String?,draft:Bool,prerelease:Bool,assets:[Asset]
    enum Failure:Error {case invalid}
    func newer(than current:String,repo:String,key:Curve25519.Signing.PublicKey)throws->Bool {
        guard !draft,!prerelease,tag_name.range(of:"^v[0-9]+[.][0-9]+[.][0-9]+$",options:.regularExpression) != nil else{throw Failure.invalid}
        guard String(tag_name.dropFirst()).compare(current,options:.numeric) == .orderedDescending else{return false}
        guard let digest=assets.first(where:{$0.name=="Noctra.dmg"})?.digest,
              digest.range(of:"^sha256:[a-f0-9]{64}$",options:.regularExpression) != nil,
              let line=body?.split(whereSeparator:{$0.isNewline}).first(where:{$0.hasPrefix("Noctra-Signature: ")}),
              let signature=Data(base64Encoded:String(line.dropFirst("Noctra-Signature: ".count))),
              key.isValidSignature(signature,for:Data("\(repo)\n\(tag_name)\nNoctra.dmg\n\(digest)".utf8)) else{throw Failure.invalid}
        return true
    }
}
@MainActor enum Updates {
    static var daily:Bool {prefs.bool(forKey:"dailyUpdates")}
    static var busy=false
    static func toggle(){
        prefs.set(!daily,forKey:"dailyUpdates")
        check()
    }
    static func check(manual:Bool=false){
        guard !busy,manual || (daily && Date().timeIntervalSince1970-prefs.double(forKey:"lastUpdateCheck")>=86400) else{return}
        let info=Bundle.main.infoDictionary ?? [:]
        guard let repo=info["NoctraRepository"] as? String,
              repo.range(of:"^[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+$",options:.regularExpression) != nil,
              let encoded=info["NoctraUpdateKey"] as? String,let bytes=Data(base64Encoded:encoded),
              let key=try? Curve25519.Signing.PublicKey(rawRepresentation:bytes),
              let version=info["CFBundleShortVersionString"] as? String,
              let url=URL(string:"https://api.github.com/repos/\(repo)/releases/latest") else {
            if manual {_=Setup.prompt("Noctra updates","Update settings are missing or invalid.")}
            return
        }
        busy=true
        prefs.set(Date().timeIntervalSince1970,forKey:"lastUpdateCheck")
        Task {
            defer{busy=false}
            let session=URLSession(configuration:.ephemeral)
            defer{session.invalidateAndCancel()}
            do {
                var request=URLRequest(url:url,timeoutInterval:15)
                request.setValue("Noctra",forHTTPHeaderField:"User-Agent")
                let (data,response)=try await session.data(for:request)
                guard (response as? HTTPURLResponse)?.statusCode==200 else{throw URLError(.badServerResponse)}
                let release=try JSONDecoder().decode(Release.self,from:data)
                guard manual || daily else{return}
                if try release.newer(than:version,repo:repo,key:key){
                    guard manual || prefs.string(forKey:"lastUpdateNotice") != release.tag_name else{return}
                    prefs.set(release.tag_name,forKey:"lastUpdateNotice")
                    if Setup.prompt("Noctra \(release.tag_name) is available","View the release on GitHub. Noctra won’t download it.","View Release"),
                       let page=URL(string:"https://github.com/\(repo)/releases/tag/\(release.tag_name)"){NSWorkspace.shared.open(page)}
                } else if manual {_=Setup.prompt("Noctra is up to date","Version \(version)")}
            } catch Release.Failure.invalid {
                if manual {_=Setup.prompt("Cannot verify this release","Noctra could not verify the release signature.")}
            } catch {
                if manual {_=Setup.prompt("Couldn’t check for updates","Try again later.")}
            }
        }
    }
}
