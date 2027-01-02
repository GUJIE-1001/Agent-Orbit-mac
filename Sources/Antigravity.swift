import AppKit
import CryptoKit

// The Gemini group in Antigravity has its own limits. Chat, third-party model
// groups and AI credits never supply a missing window or reset date here.
enum AntigravityUsage {
    enum Failure:Error {
        case missing,signIn,unavailable
        var message:String {
            switch self {
            case .missing:return tr("未找到 Antigravity 客户端或 CLI","Antigravity app or CLI unavailable")
            case .signIn:return tr("请先登录 Antigravity","Sign in to Antigravity")
            case .unavailable:return tr("暂时无法读取额度","Quota unavailable")
            }
        }
    }

    private static func percentLeft(_ fraction:Double)->Int {
        fraction>0 ? max(1,Int((fraction*100).rounded())):0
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
                let limit=WindowLimit(left:percentLeft(fraction.doubleValue),
                                      reset:reset ?? .distantFuture,minutes:mins)
                if window=="weekly" {q.week=limit} else {q.primary=limit}
            }
        }
        return q.valid ? q:nil
    }

    // Parse Connect-RPC LanguageServerService/GetUserStatus without requiring
    // a standalone agy CLI install. Only Gemini model pools are accepted.
    static func parseServerStatus(_ raw:JSON,now:Date=Date(),matching tag:String?=nil)->Quota? {
        let status=(raw["userStatus"] as? JSON) ?? raw
        let configs=((status["cascadeModelConfigData"] as? JSON)?["clientModelConfigs"] as? [JSON]) ?? []
        let planInfo=(status["planStatus"] as? JSON)?["planInfo"] as? JSON
        let planName=(planInfo?["planName"] ?? planInfo?["tierName"] ?? status["planName"]) as? String
        var q=Quota(date:now,plan:GeminiBasis.plan(planName),live:true)
        var bestPrimary:(fraction:Double,reset:Date,minutes:Int)?
        var bestWeek:(fraction:Double,reset:Date)?
        for cfg in configs {
            let label=((cfg["label"] as? String) ?? "").lowercased()
            let aliasObj=cfg["modelOrAlias"] as? JSON
            let alias=((aliasObj?["model"] as? String) ?? "").lowercased()
            let limitRaw=cfg["maxTokens"] ?? cfg["maxContextTokens"] ?? cfg["contextWindow"] ?? cfg["context_window"] ??
                cfg["maxInputTokens"] ?? aliasObj?["maxTokens"] ?? aliasObj?["contextWindow"]
            if !alias.isEmpty {ModelContextWindow.recordLimit(for:alias,limitRaw)}
            if !label.isEmpty {ModelContextWindow.recordLimit(for:label,limitRaw)}
            let isGemini=label.contains("gemini") || alias.contains("gemini")
            guard isGemini,let info=cfg["quotaInfo"] as? JSON else {continue}
            guard let fraction=(info["remainingFraction"] ?? info["remaining_fraction"]) as? NSNumber,
                  CFGetTypeID(fraction) != CFBooleanGetTypeID(),(0...1).contains(fraction.doubleValue) else {continue}
            let resetRaw=info["resetTime"] ?? info["reset_time"]
            guard let reset=unix(resetRaw),reset>now else {continue}
            let horizon=reset.timeIntervalSince(now)
            guard horizon<=Double(10080*60+7200) else {continue}
            if horizon>Double(1440*60+7200) {
                if bestWeek==nil || fraction.doubleValue < bestWeek!.fraction {
                    bestWeek=(fraction.doubleValue,reset)
                }
            } else {
                let mins=horizon>Double(300*60+7200) ? 1440:300
                if bestPrimary==nil || fraction.doubleValue < bestPrimary!.fraction {
                    bestPrimary=(fraction.doubleValue,reset,mins)
                }
            }
        }
        if let p=bestPrimary {
            q.primary=WindowLimit(left:percentLeft(p.fraction),reset:p.reset,minutes:p.minutes)
        }
        if let w=bestWeek {
            q.week=WindowLimit(left:percentLeft(w.fraction),reset:w.reset,minutes:10080)
        }
        guard q.valid else {return nil}
        if let tag,let email=status["email"] as? String,matchesEmail(email,tag:tag) {
            q.googleTag=tag
        }
        return q
    }

    static func matchesEmail(_ address:String,tag:String)->Bool {
        let clean=address.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard clean.contains("@"),clean.utf8.count<=256,
              let salt=tag.split(separator:":").first,UUID(uuidString:String(salt)) != nil else {return false}
        let digest=SHA256.hash(data:Data((String(salt)+":"+clean).utf8))
        return tag==String(salt)+":"+Data(digest).base64EncodedString()
    }

    // Never pass the CLI email to Chrome or retain it in a snapshot.
    static func matches(_ status:Data,tag:String)->Bool {
        guard status.count<=1024,let line=String(data:status,encoding:.utf8),
              let address=GeminiUsage.match(#"^\s*Signed in as ([\w.+-]+@[\w.-]+)(?: \([^\r\n()]*\)\.?)?\s*$"#,line)?[1] else {return false}
        return matchesEmail(address,tag:tag)
    }

    static let cacheKey="antigravityUsageV1"
    static func cache(_ q:Quota,to store:UserDefaults=defaults) {
        var record:JSON=["at":q.date.timeIntervalSince1970]
        record["plan"]=GeminiBasis.plan(q.plan)
        for (k,v) in [("session",q.primary),("week",q.week)] {
            if let v {
                record[k]=Double(v.left)
                record[k+"Reset"]=v.reset.timeIntervalSince1970
                record[k+"Mins"]=v.minutes
            }
        }
        store.set(record,forKey:cacheKey)
    }
    static func cached(from store:UserDefaults=defaults,now:Date=Date())->Quota? {
        guard let values=store.dictionary(forKey:cacheKey),let date=unix(values["at"]),
              date<=now.addingTimeInterval(60) else {return nil}
        func window(_ k:String,_ fallbackMins:Int)->WindowLimit? {
            let mins=(values[k+"Mins"] as? NSNumber)?.intValue ?? fallbackMins
            guard [300,1440,10080].contains(mins),
                  let value=(values[k] as? NSNumber)?.intValue,(0...100).contains(value),
                  let end=unix(values[k+"Reset"]),end>now,
                  end.timeIntervalSince(date)<=Double(mins*60+7200) else {return nil}
            return WindowLimit(left:value,reset:end,minutes:mins)
        }
        let plan=GeminiBasis.plan(values["plan"] as? String)
        let q=Quota(primary:window("session",300),week:window("week",10080),date:date,plan:plan,live:true)
        return q.valid ? q:nil
    }

    // Invoked on demand on a utility queue. Uses bundled or CLI agy first, then
    // falls back to the running Antigravity local language server Connect-RPC.
    static func read(matching tag:String?=nil)->Result<Quota,Failure> {
        let gemApp=NSWorkspace.shared.urlForApplication(withBundleIdentifier:Agent.gemini.bundle)
        let agApp=NSWorkspace.shared.urlForApplication(withBundleIdentifier:Agent.antigravity.bundle)
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.google.Antigravity")
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.google.antigravity-ide")
        var paths=[home+"/.local/bin/agy","/opt/homebrew/bin/agy","/usr/local/bin/agy",
                   home+"/.bun/bin/agy",home+"/.npm-global/bin/agy",home+"/.volta/bin/agy"]
        if let agApp {
            paths.append(agApp.appendingPathComponent("Contents/Helpers/agy").path)
            paths.append(agApp.appendingPathComponent("Contents/Resources/app/bin/agy").path)
            paths.append(agApp.appendingPathComponent("Contents/Resources/bin/agy").path)
        }
        if let gemApp {paths.append(gemApp.appendingPathComponent("Contents/Helpers/agy").path)}
        var cliFailure:Failure = .missing
        if let exe=paths.first(where:fm.isExecutableFile(atPath:)) {
            if let body=run(exe,["usage","--json"]) {
                if let raw=dict(body),var q=parse(raw) {
                    if let tag,let status=run(exe,["login","--status"]),matches(status,tag:tag) {q.googleTag=tag}
                    return .success(q)
                }
                let msg=String(decoding:body.prefix(512),as:UTF8.self).lowercased()
                cliFailure = msg.contains("sign in") || msg.contains("not logged in") ? .signIn:.unavailable
            } else {
                cliFailure = .unavailable
            }
        }
        if let rpc=readLocalServer(matching:tag) {return .success(rpc)}
        return .failure(cliFailure)
    }

    struct LocalServer:Equatable {
        let pid:pid_t
        let csrfToken:String
        let hintPort:Int?
    }

    static func parseServerProcesses(_ psOutput:String)->[LocalServer] {
        var found=[LocalServer]()
        for rawLine in psOutput.split(whereSeparator:\.isNewline) {
            let line=rawLine.trimmingCharacters(in:.whitespaces)
            let lower=line.lowercased()
            guard lower.contains("language_server") else {continue}
            guard lower.contains("antigravity") || lower.contains("jetski") else {continue}
            let parts=line.split(separator:" ",maxSplits:1,omittingEmptySubsequences:true)
            guard parts.count==2,let pid=pid_t(parts[0]),pid>1 else {continue}
            let cmd=String(parts[1])
            guard let csrf=flagValue("--csrf_token",in:cmd) ?? flagValue("--csrf-token",in:cmd),
                  !csrf.isEmpty,csrf.utf8.count<=256 else {continue}
            let portStr=flagValue("--server_port",in:cmd) ?? flagValue("--extension_server_port",in:cmd)
            let port=portStr.flatMap(Int.init).flatMap{(1024...65535).contains($0) ? $0:nil}
            found.append(LocalServer(pid:pid,csrfToken:csrf,hintPort:port))
        }
        return found
    }

    static func parseListeningPorts(_ lsofOutput:String)->[Int] {
        var ports=[Int](),seen=Set<Int>()
        for line in lsofOutput.split(whereSeparator:\.isNewline) {
            let s=String(line)
            guard s.contains("LISTEN"),let colon=s.lastIndex(of:":") else {continue}
            let after=s[s.index(after:colon)...].prefix(while:\.isNumber)
            guard let port=Int(after),(1024...65535).contains(port),seen.insert(port).inserted else {continue}
            ports.append(port)
        }
        return ports
    }

    private static func flagValue(_ flag:String,in cmd:String)->String? {
        guard let range=cmd.range(of:flag) else {return nil}
        let rest=cmd[range.upperBound...]
        if rest.first=="=" {
            return String(rest.dropFirst().prefix(while:{!$0.isWhitespace})).trimmingCharacters(in:.init(charactersIn:"\"'"))
        }
        let trimmed=rest.drop(while:\.isWhitespace)
        guard !trimmed.isEmpty else {return nil}
        return String(trimmed.prefix(while:{!$0.isWhitespace})).trimmingCharacters(in:.init(charactersIn:"\"'"))
    }

    private static func readLocalServer(matching tag:String?)->Quota? {
        guard let psData=run("/bin/ps",["-ax","-o","pid=,command="],timeoutSeconds:3,maxBytes:512*1024),
              let psText=String(data:psData,encoding:.utf8) else {return nil}
        for server in parseServerProcesses(psText).prefix(3) {
            var ports=[Int]()
            if let lsof=run("/usr/sbin/lsof",["-nP","-a","-p",String(server.pid),"-iTCP","-sTCP:LISTEN"],timeoutSeconds:3,maxBytes:128*1024),
               let text=String(data:lsof,encoding:.utf8) {
                ports=parseListeningPorts(text)
            }
            if let hint=server.hintPort,!ports.contains(hint) {ports.append(hint)}
            for port in ports.prefix(6) {
                if let body=postUserStatus(port:port,csrf:server.csrfToken),
                   let raw=dict(body),let q=parseServerStatus(raw,matching:tag) {
                    return q
                }
            }
        }
        return nil
    }

    private final class LoopbackDelegate:NSObject,URLSessionDelegate,URLSessionTaskDelegate {
        func urlSession(_ session:URLSession,didReceive challenge:URLAuthenticationChallenge,
                        completionHandler:@escaping (URLSession.AuthChallengeDisposition,URLCredential?)->Void) {
            // Accept self-signed TLS only on strict IPv4 loopback.
            guard challenge.protectionSpace.host=="127.0.0.1",
                  let trust=challenge.protectionSpace.serverTrust else {
                completionHandler(.cancelAuthenticationChallenge,nil);return
            }
            completionHandler(.useCredential,URLCredential(trust:trust))
        }
        func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                        newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
            completionHandler(nil)
        }
    }

    private static func postUserStatus(port:Int,csrf:String)->Data? {
        let payload=Data(#"{"metadata":{"ideName":"antigravity","extensionName":"antigravity","locale":"en"}}"#.utf8)
        for scheme in ["http","https"] {
            guard let url=URL(string:"\(scheme)://127.0.0.1:\(port)/exa.language_server_pb.LanguageServerService/GetUserStatus") else {continue}
            var req=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:2.5)
            req.httpMethod="POST"
            req.httpBody=payload
            req.httpShouldHandleCookies=false
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.setValue("1",forHTTPHeaderField:"Connect-Protocol-Version")
            req.setValue(csrf,forHTTPHeaderField:"X-Codeium-Csrf-Token")
            let config=URLSessionConfiguration.ephemeral
            config.urlCache=nil;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
            config.timeoutIntervalForResource=3
            let delegate=LoopbackDelegate()
            let session=URLSession(configuration:config,delegate:delegate,delegateQueue:nil)
            defer {session.invalidateAndCancel()}
            let sem=DispatchSemaphore(value:0)
            var out:Data?
            session.dataTask(with:req) { data,resp,_ in
                if (resp as? HTTPURLResponse)?.statusCode==200,let data,data.count<=512*1024 {out=data}
                sem.signal()
            }.resume()
            if sem.wait(timeout:.now()+3.2) == .success,let out {return out}
        }
        return nil
    }

    private static func run(_ exe:String,_ args:[String],timeoutSeconds:Double=15,maxBytes:Int=128*1024)->Data? {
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
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+timeoutSeconds,execute:timeout)
        defer {
            timeout.cancel()
            try? output.fileHandleForReading.close()
            if p.isRunning {p.terminate()}
        }
        var body=Data()
        while let chunk=try? output.fileHandleForReading.read(upToCount:8192),!chunk.isEmpty {
            body.append(chunk)
            if body.count>maxBytes {return nil}
        }
        return body
    }
}
