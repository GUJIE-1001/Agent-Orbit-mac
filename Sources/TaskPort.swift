import Foundation
import CoreFoundation
import CryptoKit

// Local, per-login hook transport. No command execution or pass-through
// payloads. Validate independently of the bundled helper: any process in the
// same login session may address this port.
final class TaskPort {
    var event:((ProviderTurn)->Bool)?
    var browser:((ProviderTurn)->Bool)?
    private let name:String
    private var port:CFMessagePort?
    private var starts=[SHA256.Digest:Date]()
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
                var accepted=false
                if let data,CFDataGetLength(data)<=256,let info,
                   let owner=Unmanaged<Receiver>.fromOpaque(info).takeUnretainedValue().owner {
                    accepted=owner.receive(data as Data,now:Date(),operation:operation)
                }
                return Unmanaged.passRetained(Data([accepted ? 1:0]) as CFData)
            },&context,&unused)
        }
        guard let local,!unused.boolValue else {return}
        port=local
        CFMessagePortSetDispatchQueue(local,.main)
    }

    func stop() {
        if let port {CFMessagePortInvalidate(port);self.port=nil}
        starts.removeAll()
    }
    deinit {stop()}

    // Wire format: provider TAB task_id TAB state [ TAB count_or_request_id ].
    // IDs are opaque and are never echoed or interpreted as filenames.
    private static func valid(_ id:String,operation:Int32)->Bool {
        if operation==2 {return id.utf8.count==36 && UUID(uuidString:id) != nil}
        guard (1...96).contains(id.utf8.count),id.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45,46,95].contains($0)
        }) else {return false}
        let value=id.lowercased()
        return !["sk-","xai-","ghp_","github_pat_","akia","aiza","xoxb-","xoxp-","eyj"].contains(where:{value.hasPrefix($0)})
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
