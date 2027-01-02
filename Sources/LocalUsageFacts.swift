import Foundation

// Temporary metadata for one scratch read. Never add a path, request text,
// or session identifier to ProviderEvent (which may be saved to disk).
final class LocalFactCapture {
    private struct Detail {
        let date:Date, tokens:Int
        var path:String?,root:String?,interval:DateInterval?,write:Int?,model:String?
    }
    private var details=[String:Detail]()
    private var conflicts=Set<String>()

    struct CursorSession {
        private var workspace=ProjectLocation()
        private var request:Date?
        private var session:String?
        mutating func observe(_ row:JSON,event:ProviderEvent?,capture:LocalFactCapture) {
            let msg=row["message"] as? JSON
            let role=(msg?["role"] ?? row["role"]) as? String
            if let id=(row["sessionId"] ?? row["session_id"]) as? String,id != session {
                if session != nil {workspace=ProjectLocation();request=nil}
                session=id
            }
            if row["type"] as? String == "session" {workspace=ProjectLocation();request=nil}
            if role != "tool" && role != "toolResult" {
                if let msg {workspace.update(msg)}
                workspace.update(row)
            }
            if role=="user" || role=="tool" || role=="toolResult" {
                request=unix(row["timestamp"] ?? msg?["timestamp"] ?? row["createdAt"])
            }
            if let event {capture.record(event,row:row,workspace:workspace,request:request)}
            if role=="assistant" || event != nil {request=nil}
        }
    }

    func record(_ event:ProviderEvent,row:JSON,workspace:ProjectLocation=ProjectLocation(),request:Date?=nil) {
        let msg=row["message"] as? JSON,time=row["time"] as? JSON
        let usage=(row["tokens"] ?? msg?["usage"] ?? row["usage"] ?? row["tokenUsage"]) as? JSON
        let cache=usage?["cache"] as? JSON
        let writes=cache?["write"] ?? usage?["cacheWrite"] ?? usage?["cacheWriteTokens"] ??
            usage?["cache_creation_input_tokens"] ?? usage?["inputCacheCreation"] ?? usage?["input_cache_creation"]
        let start=unix(time?["created"] ?? row["startedAt"] ?? row["started_at"]) ?? request
        let end=unix(time?["completed"] ?? row["completedAt"] ?? row["completed_at"]) ?? event.date
        var location=workspace
        if let msg {location.update(msg)}
        location.update(row)
        record(event,path:location.path,start:start,end:end,write:writes as? Int,root:location.root)
    }

    func record(_ event:ProviderEvent,path:String?,start:Date?,end:Date?,write:Int?,root:String?=nil) {
        var interval:DateInterval?
        if let start,let end,start<end,start.timeIntervalSince1970>=946684800,end.timeIntervalSinceNow<300 {
            interval=DateInterval(start:start,end:end)
        }
        let write=write.flatMap{$0>=0 && $0<=(event.miss ?? event.input ?? 0) ? $0:nil}
        guard path != nil || root != nil || interval != nil || write != nil || event.id.hasPrefix("local:kimi:") else {return}
        var detail=Detail(date:event.date,tokens:event.total,path:UsageFact.localPath(path ?? root),root:UsageFact.localPath(root),
                          interval:interval,write:write,model:event.model)
        if let old=details[event.id] {
            // A fork can copy a message into an unrelated workspace. Keep
            // the ledger's single event but never pick one path arbitrarily.
            if let a=old.path,let b=detail.path,a != b {conflicts.insert(event.id)}
            if old.tokens>event.total {return}
            if old.tokens==event.total {
                if old.date<event.date {return}
                if old.date==event.date {
                    detail.path=detail.path ?? old.path
                    detail.root=detail.root ?? old.root
                    detail.interval=detail.interval ?? old.interval
                    detail.write=detail.write ?? old.write
                }
            }
        }
        details[event.id]=detail
    }

    func fact(_ event:ProviderEvent,provider:ProviderID)->UsageFact {
        let detail=details[event.id].flatMap{$0.date==event.date && $0.tokens==event.total ? $0:nil}
        return UsageFact(service:.provider(provider),date:event.date,tokens:event.total,
                         path:conflicts.contains(event.id) ? nil:detail?.path,
                         cache:CacheSample.measured(event.hit,event.input),interval:detail?.interval,
                         model:event.model=="kimi-work" ? detail?.model:event.model,
                         input:event.input,output:event.output,cacheWrite:detail?.write,
                         projectRoot:conflicts.contains(event.id) ? nil:detail?.root)
    }
}
