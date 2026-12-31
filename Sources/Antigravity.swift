import AppKit
import CryptoKit

// The Gemini group in agy has its own limits. Chat, third-party model groups
// and AI credits never supply a missing window or reset date here.
enum AntigravityUsage {
    enum Failure:Error {
        case missing,signIn,unavailable
        var message:String {
            switch self {
            case .missing:return tr("未找到 Antigravity CLI","Antigravity CLI unavailable")
            case .signIn:return tr("请先登录 Antigravity CLI","Sign in to Antigravity CLI")
            case .unavailable:return tr("暂时无法读取额度","Quota unavailable")
            }
        }
    }

    static func parse(_ raw:JSON,now:Date=Date())->Quota? {
        guard raw["status"] as? String=="SUCCESS",let command=raw["command"] as? JSON,
              command["name"] as? String=="usage",let data=command["data"] as? JSON,
              let groups=data["groups"] as? [JSON] else {return nil}
        let plan=GeminiBasis.plan((data["plan"] ?? data["subscription_tier"]) as? String)
        var q=Quota(date:now,plan:plan,live:true)
        for group in groups {
            let name=(group["name"] as? String)?.lowercased()
            let general=name=="gemini models" || name=="gemini"
            for item in group["buckets"] as? [JSON] ?? [] {
                guard let window=item["window"] as? String,["5h","weekly","daily"].contains(window),
                      ((item["id"] as? String)=="gemini-"+window || (general && item["id"]==nil)),
                      (item["disabled"] as? Bool) != true,(item["enabled"] as? Bool) != false,
                      let fraction=item["remaining_fraction"] as? NSNumber,CFGetTypeID(fraction) != CFBooleanGetTypeID(),
                      (0...1).contains(fraction.doubleValue) else {continue}
                let mins=window=="weekly" ? 10080:window=="daily" ? 1440:300
                let reset=unix(item["reset_time"])
                if let reset {
                    guard reset>now,reset.timeIntervalSince(now)<=Double(mins*60+7200) else {continue}
                } else if item["reset_time"] != nil {continue}
                let limit=WindowLimit(left:Int((fraction.doubleValue*100).rounded()),
                                      reset:reset ?? .distantFuture,minutes:mins)
                if window=="weekly" {q.week=limit} else {q.primary=limit}
            }
        }
        return q.valid ? q:nil
    }

    // Never pass the CLI email to Chrome or retain it in a snapshot.
    static func matches(_ status:Data,tag:String)->Bool {
        guard status.count<=1024,let line=String(data:status,encoding:.utf8),
              let address=GeminiUsage.match(#"^\s*Signed in as ([\w.+-]+@[\w.-]+)(?: \([^\r\n()]*\)\.?)?\s*$"#,line)?[1],
              let salt=tag.split(separator:":").first,UUID(uuidString:String(salt)) != nil else {return false}
        let digest=SHA256.hash(data:Data((String(salt)+":"+address.lowercased()).utf8))
        return tag==String(salt)+":"+Data(digest).base64EncodedString()
    }

    // Invoked on demand on a utility queue. Use only the client's own login.
    static func read(matching tag:String?=nil)->Result<Quota,Failure> {
        let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:Agent.gemini.bundle)
        var paths=[home+"/.local/bin/agy","/opt/homebrew/bin/agy","/usr/local/bin/agy"]
        if let app {paths.append(app.appendingPathComponent("Contents/Helpers/agy").path)}
        guard let exe=paths.first(where:fm.isExecutableFile(atPath:)) else {return .failure(.missing)}
        guard let body=run(exe,["usage","--json"]) else {return .failure(.unavailable)}
        guard let raw=dict(body),var q=parse(raw) else {
            let msg=String(decoding:body.prefix(512),as:UTF8.self).lowercased()
            return .failure(msg.contains("sign in") || msg.contains("not logged in") ? .signIn:.unavailable)
        }
        if let tag,let status=run(exe,["login","--status"]),matches(status,tag:tag) {q.googleTag=tag}
        return .success(q)
    }

    private static func run(_ exe:String,_ args:[String])->Data? {
        let p=Process(),output=Pipe()
        p.executableURL=URL(fileURLWithPath:exe)
        p.arguments=args
        p.currentDirectoryURL=fm.homeDirectoryForCurrentUser
        p.qualityOfService = .utility
        p.standardInput=FileHandle.nullDevice
        p.standardOutput=output
        p.standardError=output
        do {try p.run()} catch {return nil}
        let timeout=DispatchWorkItem{if p.isRunning {p.terminate()}}
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+15,execute:timeout)
        defer {
            timeout.cancel()
            try? output.fileHandleForReading.close()
            if p.isRunning {p.terminate()}
        }
        var body=Data()
        while let chunk=try? output.fileHandleForReading.read(upToCount:8192),!chunk.isEmpty {
            body.append(chunk)
            if body.count>128*1024 {return nil}
        }
        return body
    }
}
