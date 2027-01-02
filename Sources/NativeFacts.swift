import Foundation
import Darwin

extension TokenIndex {
    // Capture on the index queue, then invoke and discard on a utility queue.
    // No directory discovery, persistent metadata, or new idle work. A deleted,
    // compressed or changing source keeps its ledger total under Unassigned.
    func nativeFactReader(since:Date?=nil,deepAPI:Bool=false)->(_ cancelled:()->Bool)->[UsageFact] {
        let (files,meters)=projectionSnapshot()
        return { cancelled in
            var usage=[UsageFact](),seen=Set<String>(),positions=[String:Int]()
            let first=since.flatMap{Calendar.current.dateInterval(of:.hour,for:$0)?.start}
            for file in files {
                if cancelled() {return []}
                guard let meter=meters[file.key],file.file.pathExtension != "zst" else {continue}
                var calls=[ClaudeCall]()
                if let code=meter.codeCalls {
                    // Same first-message-wins order as the ledger, even when
                    // the earlier copy has subsequently become unavailable.
                    for call in code {
                        let first=seen.insert(call.id).inserted
                        if call.at >= (since ?? .distantPast),first || positions[call.id] != nil {calls.append(call)}
                    }
                    guard !calls.isEmpty else {continue}
                } else if let first,!meter.hours.keys.contains(where:{Double($0)>=first.timeIntervalSince1970}) {
                    continue
                }
                guard meter.size==file.size,meter.stamp==file.stamp else {continue}
                autoreleasepool {
                    let facts=NativeFacts.read(file,calls:calls,deepAPI:deepAPI,cancelled:cancelled)
                    if file.agent == .claude {
                        for (call,fact) in zip(calls,facts) {
                            // A fork can copy a message into a different
                            // workspace. Preserve its count and drop the path.
                            if let i=positions[call.id] {
                                if let path=UsageFact.localPath(fact.path),path != UsageFact.localPath(usage[i].path) {
                                    usage[i].path=nil
                                }
                                if let name=fact.model,name != usage[i].model {usage[i].model=nil}
                            } else {
                                positions[call.id]=usage.count
                                usage.append(fact)
                            }
                        }
                        return
                    }
                    for fact in facts where fact.date >= (since ?? .distantPast) {usage.append(fact)}
                }
            }
            return cancelled() ? []:usage
        }
    }
}

// Read-only state for a single rollout. A child shares its root's ledger
// key but has its own turn_id, model and working directory.
struct CodexTurnMetadata {
    private struct Fields {
        var id:String?,model:String?
        var location=ProjectLocation()

        mutating func update(_ row:JSON,_ payload:JSON) {
            location.update(row)
            location.update(payload)
            model=NativeFacts.model(payload["model"] ?? row["model"]) ?? model
        }
    }
    private var session=Fields(),current=Fields(),upcoming:Fields?
    private var started=false
    private(set) var start:Date?
    var cwd:String? {current.location.path ?? session.location.path}
    var root:String? {current.location.root ?? session.location.root}
    var model:String? {current.model ?? session.model}
    func context(_ turnID:String?)->(path:String?,root:String?,model:String?,start:Date?) {
        guard let turnID,!turnID.isEmpty,turnID != current.id else {return (cwd,root,model,start)}
        guard let upcoming,upcoming.id==turnID else {return (nil,nil,nil,nil)}
        return (upcoming.location.path ?? session.location.path,upcoming.location.root ?? session.location.root,
                upcoming.model ?? session.model,nil)
    }

    mutating func accept(_ row:JSON,_ payload:JSON,after last:Date?=nil) {
        let type=row["type"] as? String
        let id=(payload["turn_id"] as? String).flatMap{!$0.isEmpty && $0.utf8.count<=256 ? $0:nil}
        switch type {
        case "session_meta":
            self=Self()
            session.update(row,payload)
        case "turn_context":
            if let id,id != current.id {
                if started {
                    if upcoming?.id != id {upcoming=Fields(id:id)}
                    upcoming?.update(row,payload)
                    return
                }
                current=Fields(id:id)
            }
            let before=cwd
            current.update(row,payload)
            // A workspace switch starts a new observed interval. Never
            // charge the new workspace for time spent at the previous one.
            if started,before != cwd,before != nil || (last ?? .distantPast)>=(start ?? .distantFuture) {
                let earliest=max(start ?? .distantPast,last ?? .distantPast)
                start=unix(row["timestamp"]).flatMap{$0>=earliest ? $0:nil}
            }
        case "event_msg":
            switch payload["type"] as? String {
            case "task_started":
                if let id,let upcoming,upcoming.id==id {current=upcoming}
                else if id==nil || id != current.id {current=Fields(id:id)}
                upcoming=nil
                current.update(row,payload)
                started=true
                start=unix(row["timestamp"]) ?? unix(payload["started_at"])
            case "task_complete","turn_aborted":
                if let id,id != current.id {
                    if upcoming?.id==id {upcoming=nil}
                    return
                }
                current=Fields()
                started=false
                start=nil
            default:break
            }
        default:break
        }
    }
}

private enum NativeFacts {
    static func model(_ raw:Any?)->String? {
        guard let value=raw as? String,!value.isEmpty,value.utf8.count<=200 else {return nil}
        return value
    }
    static func interval(_ start:Date?,_ end:Date)->DateInterval? {
        guard let start,start<end else {return nil}
        return DateInterval(start:start,end:end)
    }

    static func read(_ source:TokenIndex.Source,calls:[ClaudeCall],deepAPI:Bool,cancelled:()->Bool)->[UsageFact] {
        let url=source.file
        guard url.standardizedFileURL.path==url.resolvingSymlinksInPath().path else {return []}
        let fd=open(url.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else {return []}
        defer {close(fd)}
        let input=FileHandle(fileDescriptor:fd,closeOnDealloc:false)
        func matches()->Bool {
            var s=stat()
            guard fstat(fd,&s)==0,s.st_mode & S_IFMT == S_IFREG,s.st_size==source.size,
                  let attrs=try? fm.attributesOfItem(atPath:url.path),
                  attrs[.systemFileNumber] as? UInt64==s.st_ino,
                  attrs[.modificationDate] as? Date==source.stamp,
                  let born=attrs[.creationDate] as? Date else {return false}
            return source.key=="\(source.agent.rawValue)-\(s.st_ino)-\(born.timeIntervalSince1970)"
        }
        guard matches() else {return []}
        do {
            let facts:[UsageFact]
            switch source.agent {
            case .openAI:facts=try codex(input,cancelled)
            case .claude:facts=try claude(input,calls,deepAPI,cancelled)
            case .antigravity:facts=try gravity(input,cancelled)
            case .gemini:facts=try gemini(input,source,cancelled)
            }
            return !cancelled() && matches() ? facts:[]
        } catch {return []}
    }

    static func codex(_ input:FileHandle,_ cancelled:()->Bool)throws->[UsageFact] {
        var meter=MeterFile(),facts=[UsageFact]()
        var turn=CodexTurnMetadata()
        let count=Data(#""token_count""#.utf8),modelTag=Data(#""model""#.utf8),turnTag=Data(#""turn_id""#.utf8)
        let metadata=["session_meta","turn_context","task_started","task_complete","turn_aborted"].map{Data($0.utf8)}
        try lines(input,limit:1024*1024,cancelled:cancelled) { data in
            if data.count<16384,data.range(of:count) != nil {
                meter.codex(data) { at,n,split,cache in
                    // A missing breakdown alone does not erase the model.
                    // A larger aggregate cannot inherit just the last call's
                    // identity, and conflicting explicit model IDs stay unknown.
                    var context=turn.context(nil)
                    if split==nil || data.range(of:modelTag) != nil || data.range(of:turnTag) != nil,
                       let payload=dict(data)?["payload"] as? JSON {
                        context=turn.context(payload["turn_id"] as? String)
                        context.model=CodexUsage.rateModel(payload,amount:n,turnModel:context.model)
                    }
                    facts.append(UsageFact(service:.native(.openAI),date:at,tokens:n,path:context.path,cache:cache,
                                           interval:interval(context.start,at),model:context.model,input:split?.input,output:split?.output,
                                           projectRoot:context.root))
                }
            }
            guard metadata.contains(where:{data.range(of:$0) != nil}),let item=dict(data),
                  let payload=item["payload"] as? JSON else {return}
            turn.accept(item,payload,after:facts.last?.date)
        }
        return facts
    }

    static func claude(_ input:FileHandle,_ calls:[ClaudeCall],_ deepAPI:Bool,_ cancelled:()->Bool)throws->[UsageFact] {
        var workspace=ProjectLocation(),details=[String:(location:ProjectLocation,name:String?)]()
        var conflicts=Set<String>()
        try lines(input,limit:1024*1024,cancelled:cancelled) { data in
            guard ProjectLocation.tags.contains(where:{data.range(of:$0) != nil}),let row=dict(data) else {return}
            workspace.update(row)
            guard row["type"] as? String=="assistant",let message=row["message"] as? JSON,message["usage"] is JSON,
                  let id=(message["id"] as? String).flatMap({$0.isEmpty ? nil:$0}) ??
                        (row["requestId"] as? String).flatMap({$0.isEmpty ? nil:"req:"+$0}),id.utf8.count<=200 else {return}
            var location=workspace
            location.update(message)
            let name=model(message["model"]) ?? details[id]?.name
            if let prior=details[id]?.name,prior != name {conflicts.insert(id)}
            details[id]=(location,name)
        }
        // Streaming edits and cache creation breakdowns are already reconciled
        // in the read-only call snapshot. Do not count each transcript line.
        return calls.map { call in
            let meta=details[call.id]
            let service:ServiceCard=deepAPI && call.deepOutput != nil ? .provider(.deepseek):.native(.claude)
            return UsageFact(service:service,date:call.at,tokens:call.amount,path:meta?.location.path,cache:call.cache,
                interval:interval(call.observedStart ? call.start:nil,call.at),model:conflicts.contains(call.id) ? nil:meta?.name,
                input:call.split?.input,output:call.split?.output,cacheWrite:call.write,projectRoot:meta?.location.root)
        }
    }

    static func gravity(_ input:FileHandle,_ cancelled:()->Bool)throws->[UsageFact] {
        var starts=[Int:Date](),steps=[Int:(ProviderEvent,ProjectLocation,String?,Bool)](),workspace=ProjectLocation()
        try lines(input,limit:1024*1024,cancelled:cancelled) { data in
            guard let row=dict(data) else {return}
            workspace.update(row)
            guard let step=row["step_index"] as? Int,step>=0,let stamp=row["created_at"] as? String,
                  let at=unix(stamp) else {return}
            if row["type"] as? String=="USER_INPUT" {starts[step]=at;return}
            guard row["type"] as? String=="PLANNER_RESPONSE",row["source"] as? String=="MODEL",
                  let name=row["model"] as? String,!name.isEmpty,
                  let event=CodeActivityReader.gravityEvent(row,step:step,at:at) else {return}
            steps[step]=(event,workspace,model(name),row["cache_read_tokens"] is NSNumber)
        }
        var start:Date?,facts=[UsageFact]()
        for step in Set(starts.keys).union(steps.keys).sorted() {
            if let date=starts[step] {start=date}
            guard let (event,location,name,hasCache)=steps[step],event.date.timeIntervalSinceNow<300 else {continue}
            let sample=hasCache ? CacheSample.measured(event.hit,event.input):nil
            facts.append(UsageFact(service:.native(.antigravity),date:event.date,tokens:event.total,path:location.path,cache:sample,
                                   interval:interval(start,event.date),model:name,input:event.input,output:event.output,
                                   projectRoot:location.root))
        }
        return facts
    }

    static func gemini(_ input:FileHandle,_ source:TokenIndex.Source,_ cancelled:()->Bool)throws->[UsageFact] {
        var workspace=ProjectLocation(),start:Date?,seen=[String:UsageFact](),summary=[UsageFact]()
        func fact(_ sample:TokenIndex.GeminiSample,_ name:String?,_ from:Date?)->UsageFact {
            UsageFact(service:.native(.gemini),date:sample.at,tokens:sample.total,path:workspace.path,cache:sample.cache,
                      interval:interval(from,sample.at),model:name,input:sample.split?.input,output:sample.split?.output,
                      projectRoot:workspace.root)
        }
        func accept(_ item:JSON) {
            workspace.update(item)
            let time=unix(item["timestamp"] ?? item["created_at"])
            if item["type"] as? String=="user" {start=time}
            if item["type"] as? String != "user",item["tokens"] != nil || item["usageMetadata"] != nil,
               let time,let sample=TokenIndex.GeminiSample(item,at:time,headless:false) {
                let key=(item["id"] as? String).flatMap{!$0.isEmpty && $0.utf8.count<=256 ? $0:nil}
                seen[key ?? String(time.timeIntervalSince1970)]=fact(sample,model(item["model"]),start)
            } else if let stats=(item["stats"] ?? (item["result"] as? JSON)?["stats"]) as? JSON {
                let at=time ?? source.stamp
                let models=stats["models"] as? [String:JSON]
                let rows=models?.compactMap { name,data in
                    TokenIndex.GeminiSample(data,at:at,headless:true).map{fact($0,model(name),nil)}
                } ?? []
                if !rows.isEmpty {summary=rows}
                else if let sample=TokenIndex.GeminiSample(stats,at:at,headless:true) {
                    summary=[fact(sample,model(stats["model"]),nil)]
                }
            }
        }
        if source.file.pathExtension=="json" {
            guard source.size<=16*1024*1024,let data=try input.read(upToCount:Int(source.size)),let root=dict(data) else {return []}
            workspace.update(root)
            if let messages=root["messages"] as? [JSON] {
                for message in messages {
                    if cancelled() {return []}
                    accept(message)
                }
            }
            accept(root)
        } else {
            try lines(input,limit:1024*1024,cancelled:cancelled) {data in if let row=dict(data) {accept(row)}}
        }
        return (seen.isEmpty ? summary:Array(seen.values)).filter{$0.date.timeIntervalSince1970>0 && $0.date.timeIntervalSinceNow<300}
    }
}
