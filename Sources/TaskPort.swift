import Foundation
import CoreFoundation
import CryptoKit

// Explicit user-driven interactive prompt delivered by an opt-in local CLI hook
// (`orbit-task ... --wait`). Never executes commands or auto-approves requests.
struct InteractivePrompt:Equatable {
    enum Kind:String,Codable {case permission,question}
    enum Decision:Equatable {
        case allow,deny,reply(String),open,cancelled
        func jsonData()->Data {
            var obj:[String:Any]=["status":"resolved"]
            switch self {
            case .allow:obj["decision"]="allow"
            case .deny:obj["decision"]="deny"
            case .reply(let text):obj["decision"]="reply";obj["answer"]=text
            case .open:obj["decision"]="open"
            case .cancelled:obj["decision"]="cancelled"
            }
            return (try? JSONSerialization.data(withJSONObject:obj)) ?? Data(#"{"status":"resolved","decision":"cancelled"}"#.utf8)
        }
    }
    let id:String
    let source:String
    let kind:Kind
    let title:String
    let options:[String]
    let createdAt:Date

    func isPending(at now:Date=Date())->Bool {
        (0...180).contains(now.timeIntervalSince(createdAt))
    }
    func accepts(_ decision:Decision)->Bool {
        switch decision {
        case .allow,.deny:return kind == .permission
        case .reply(let text):return kind == .question && !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        case .open,.cancelled:return true
        }
    }

    var card:ServiceCard? {
        switch source {
        case "codex","chatgpt","openai":return .native(.openAI)
        case "gemini":return .native(.gemini)
        case "antigravity","agy":return .native(.antigravity)
        case "claude":return .native(.claude)
        default:return ProviderID(rawValue:source).map(ServiceCard.provider)
        }
    }
    var displayName:String {
        switch source {
        case "codex":return "Codex"
        case "claude":return "Claude Code"
        case "antigravity","agy":return "Antigravity"
        case "gemini":return "Gemini CLI"
        default:return card?.name ?? source.capitalized
        }
    }
    var headline:String {
        kind == .permission ? tr("需要你确认权限","Permission needed") : tr("需要你回答","Waiting for your answer")
    }
    var caption:String {
        if !title.isEmpty && !defaults.bool(forKey:"private") {return title}
        return kind == .permission ? tr("来自本机 CLI 钩子的授权请求","Local CLI hook approval request")
                                   : tr("来自本机 CLI 钩子的提问","Local CLI hook question")
    }
}

// Local, per-login hook transport. No command execution or pass-through
// payloads. Validate independently of the bundled helper: any process in the
// same login session may address this port.
final class TaskPort {
    var event:((ProviderTurn)->Bool)?
    var browser:((ProviderTurn)->Bool)?
    var interactivePrompt:((InteractivePrompt)->Bool)?
    var interactiveCancelled:((String)->Void)?
    private let name:String
    private var port:CFMessagePort?
    private var starts=[SHA256.Digest:Date]()
    private var pendingInteractive=[String:InteractivePrompt]()
    private var resolvedInteractive=[String:(decision:InteractivePrompt.Decision,at:Date)]()
    private final class Receiver {weak var owner:TaskPort?}

    init(name:String="local.clearlove.AgentIsland.task.v1.\(getuid())") {self.name=name}
    func start() {
        guard port==nil else {return}
        let receiver=Receiver()
        receiver.owner=self
        var context=CFMessagePortContext(version:0,info:Unmanaged.passUnretained(receiver).toOpaque(),
            retain:{ ptr in
                _=Unmanaged<Receiver>.fromOpaque(ptr!).retain()
                return ptr
            },release:{ ptr in
                Unmanaged<Receiver>.fromOpaque(ptr!).release()
            },copyDescription:nil)
        var unused=DarwinBoolean(false)
        let local=withExtendedLifetime(receiver) {
            CFMessagePortCreateLocal(nil,name as CFString,{ _,operation,data,info in
                guard let data,let info,
                      let owner=Unmanaged<Receiver>.fromOpaque(info).takeUnretainedValue().owner else {
                    return Unmanaged.passRetained(Data([0]) as CFData)
                }
                let reply=owner.handleMessage(data as Data,now:Date(),operation:operation)
                return Unmanaged.passRetained(reply as CFData)
            },&context,&unused)
        }
        guard let local,!unused.boolValue else {return}
        port=local
        CFMessagePortSetDispatchQueue(local,.main)
    }

    func stop() {
        if let port {CFMessagePortInvalidate(port);self.port=nil}
        starts.removeAll()
        pendingInteractive.removeAll()
        resolvedInteractive.removeAll()
    }
    deinit {stop()}

    func resolveInteractive(_ id:String,decision:InteractivePrompt.Decision,now:Date=Date()) {
        guard Thread.isMainThread else {return}
        pruneInteractive(now:now)
        guard let prompt=pendingInteractive[id],prompt.accepts(decision) else {return}
        pendingInteractive[id]=nil
        resolvedInteractive[id]=(decision,now)
    }

    func pruneInteractive(now:Date) {
        let expired=pendingInteractive.values.filter{!$0.isPending(at:now)}
        for item in expired {
            pendingInteractive[item.id]=nil
            interactiveCancelled?(item.id)
        }
        resolvedInteractive=resolvedInteractive.filter{now.timeIntervalSince($0.value.at)<=60}
    }

    private static let allowedSources:Set<String>=Set(
        ["codex","chatgpt","openai","gemini","antigravity","agy","claude"]+ProviderID.allCases.map(\.rawValue)
    )
    private static let secretPrefixes=["sk-","xai-","ghp_","github_pat_","akia","aiza","xoxb-","xoxp-","eyj"]

    private static func safeText(_ raw:String,limit:Int)->String? {
        let cleaned=raw.split(whereSeparator:\.isNewline).joined(separator:" ").trimmingCharacters(in:.whitespacesAndNewlines)
        guard cleaned.utf8.count<=limit else {return nil}
        let low=cleaned.lowercased()
        guard !secretPrefixes.contains(where:{low.contains($0)}) else {return nil}
        return cleaned
    }

    func handleMessage(_ data:Data,now:Date,operation:Int32)->Data {
        switch operation {
        case 1,2:
            guard data.count<=256 else {return Data([0])}
            return Data([receive(data,now:now,operation:operation) ? 1:0])
        case 4:
            return Data([receiveInteractive(data,now:now) ? 1:0])
        case 5:
            return pollInteractive(data,now:now)
        case 6:
            return Data([cancelInteractive(data,now:now) ? 1:0])
        default:
            return Data([0])
        }
    }

    @discardableResult
    func receiveInteractive(_ data:Data,now:Date)->Bool {
        guard Thread.isMainThread,data.count<=1024,let obj=dict(data) else {return false}
        pruneInteractive(now:now)
        guard pendingInteractive.count<8,
              let id=obj["id"] as? String,id.utf8.count==36,UUID(uuidString:id) != nil,
              pendingInteractive[id]==nil,resolvedInteractive[id]==nil,
              let source=(obj["source"] as? String)?.lowercased(),Self.allowedSources.contains(source),
              let kindRaw=obj["kind"] as? String,let kind=InteractivePrompt.Kind(rawValue:kindRaw) else {return false}
        let title:String
        if let rawTitle=obj["title"] as? String {
            guard let clean=Self.safeText(rawTitle,limit:96) else {return false}
            title=clean
        } else {title=""}
        var options=[String]()
        if let rawOptions=obj["options"] as? [String] {
            for item in rawOptions.prefix(3) {
                guard let clean=Self.safeText(item,limit:32),!clean.isEmpty else {return false}
                options.append(clean)
            }
        }
        let prompt=InteractivePrompt(id:id,source:source,kind:kind,title:title,options:options,createdAt:now)
        guard interactivePrompt?(prompt)==true else {return false}
        pendingInteractive[id]=prompt
        return true
    }

    func pollInteractive(_ data:Data,now:Date)->Data {
        guard Thread.isMainThread,data.count<=64,let id=String(data:data,encoding:.ascii),
              id.utf8.count==36,UUID(uuidString:id) != nil else {
            return Data(#"{"status":"unknown"}"#.utf8)
        }
        pruneInteractive(now:now)
        if let done=resolvedInteractive.removeValue(forKey:id) {
            return done.decision.jsonData()
        }
        if pendingInteractive[id] != nil {
            return Data(#"{"status":"pending"}"#.utf8)
        }
        return Data(#"{"status":"unknown"}"#.utf8)
    }

    @discardableResult
    func cancelInteractive(_ data:Data,now:Date)->Bool {
        guard Thread.isMainThread,data.count<=64,let id=String(data:data,encoding:.ascii),
              id.utf8.count==36,UUID(uuidString:id) != nil else {return false}
        pruneInteractive(now:now)
        guard pendingInteractive.removeValue(forKey:id) != nil else {return false}
        interactiveCancelled?(id)
        return true
    }

    // Wire format: provider TAB task_id TAB state [ TAB count_or_request_id ].
    // IDs are opaque and are never echoed or interpreted as filenames.
    private static func valid(_ id:String,operation:Int32)->Bool {
        if operation==2 {return id.utf8.count==36 && UUID(uuidString:id) != nil}
        guard (1...96).contains(id.utf8.count),id.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45,46,95].contains($0)
        }) else {return false}
        let value=id.lowercased()
        return !secretPrefixes.contains(where:{value.hasPrefix($0)})
    }
    @discardableResult
    func receive(_ data:Data,now:Date,operation:Int32=1)->Bool {
        guard Thread.isMainThread,data.count<=256,let raw=String(data:data,encoding:.ascii) else {return false}
        guard operation==1 || operation==2 else {return false}
        let callback=operation==1 ? event:browser
        let parts=raw.components(separatedBy:"\t")
        guard (3...4).contains(parts.count),let provider=ProviderID(rawValue:parts[0]),
              Self.valid(parts[1],operation:operation),let state=ProviderTurn.State(rawValue:parts[2]),
              state != .cleared || operation==2 else {return false}
        var tokens:Int?,request:String?
        if parts.count==4 {
            let field=parts[3]
            if state.waiting {
                guard Self.valid(field,operation:operation) else {return false}
                request=field
            } else {
                guard field.utf8.count<=13,field.utf8.allSatisfy({(48...57).contains($0)}),
                      let count=Int(field),count<=1_000_000_000_000 else {return false}
                tokens=count
            }
        }
        let key=SHA256.hash(data:Data(("\(operation)\t"+parts[0]+"\t"+parts[1]).utf8))
        starts=starts.filter{now.timeIntervalSince($0.value)<=86400}
        let start=starts[key] ?? (state == .running ? now:nil)
        let turn=ProviderTurn(provider:provider,id:parts[1],start:start,at:now,state:state,tokens:tokens,requestID:request)
        guard callback?(turn)==true else {return false}
        if state.ended || state == .cleared {starts[key]=nil}
        else if let start,starts.count<128 {starts[key]=start}
        return true
    }
}
