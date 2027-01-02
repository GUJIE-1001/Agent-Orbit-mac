import Foundation
import Darwin

extension TokenIndex {
    // Match only the session identity assigned by CodeActivityReader. A
    // basename collision across Gemini projects must not select either one.
    func sessionFiles(for job:Job,total:Int?)->[(URL,Int)] {
        let sources=projectionSnapshot().0
        let matches=sources.filter { source in
            guard source.agent==job.agent else {return false}
            if job.isGeminiCLI {
                let stem=source.file.deletingPathExtension().lastPathComponent
                return job.id=="gcli:\(stem):\(job.start.timeIntervalSince1970)"
            }
            if job.isClaudeCode {return job.id=="cc:\(source.key):\(job.start.timeIntervalSince1970)"}
            if job.isGravity {return job.id.lowercased().hasPrefix(source.sessionKey+":")}
            return false
        }
        guard matches.count==1,let first=matches.first else {return []}
        return [(first.file,total ?? 0)]
    }
}

// One point per model call. Missing readings remain independent gaps. The
// inspector receives only numbers and two flags, never message or model text.
struct SessionPoint:Equatable {
    var fill:Double?
    var cache:CacheSample?
    var selected=false
    var compacted=false

    var high:Bool {(fill ?? 0)>=80}
    func missSpike(after previous:Self?)->Bool {
        guard let rate=cache?.rate,let prior=previous?.cache?.rate else {return false}
        return rate<=50 && prior-rate>=25
    }
    #if VERIFY
    static var demo:[Self] {
        let levels:[Double?]=[16,28,30,39,48,nil,54,64,69,76,83,91,24,35,39,52,61,72,76,85]
        let hits:[Int?]=[15,58,68,71,79,80,74,19,68,nil,82,87,9,38,53,62,70,72,78,43]
        return levels.indices.map{i in
            Self(fill:levels[i],cache:hits[i].map{CacheSample(hit:$0*100,miss:(100-$0)*100)},
                 selected:i>=17,compacted:i==12)
        }
    }
    #endif
}

struct SessionAnalysis {
    var detail:TaskBreakdown?
    var points=[SessionPoint]()

    static func read(_ files:[(URL,Int)],job:Job,total:Int?,cancelled:()->Bool)->Self {
        guard !cancelled(),let first=files.first else {return Self()}
        // Parallel child turns have separate context windows. Show the
        // root history only, while retaining the combined task breakdown.
        var root:URL?
        if job.agent == .openAI,let thread=job.threadID {
            let suffix=thread.uuidString.lowercased()+".jsonl"
            root=files.first{$0.0.lastPathComponent.lowercased().hasSuffix(suffix)}?.0
        } else if Set(files.map{$0.0.standardizedFileURL}).count==1 {root=first.0}
        let trace=SessionReader(job)
        var summary:TaskBreakdown?
        if job.isGeminiCLI && first.0.pathExtension=="json" {
            trace.geminiFile(first.0,cancelled:cancelled)
            summary=nil
        } else {
            let ordered=files.filter{$0.0==root}+files.filter{$0.0 != root}
            summary=TaskProjection.group(ordered,job:job,total:total,cancelled:cancelled,sessionURL:root,
                                         observe:root==nil ? nil:trace.accept)
        }
        guard !cancelled() else {return Self()}
        let result=trace.finish()
        if job.isGeminiCLI {summary=TaskBreakdown.summary(trace.geminiCalls.values,total:total)}
        guard result.contains(where:\.selected) else {return Self(detail:summary)}
        return Self(detail:summary,points:result)
    }
}

private final class SessionReader {
    private let job:Job
    private var points=[SessionPoint]()
    private var chosen=false,compacted=false
    private var meter=MeterFile(),claude=ClaudeLog()
    private var codexTurn=CodexTurnMetadata()
    private var positions=[String:Int]()
    private(set) var geminiCalls=[String:ProviderEvent]()
    private var steps=[Int:SessionPoint]()
    private struct ClaudeMeta {
        var model:String?,limit:Int?,context:TurnContext?
        var compacted:Bool,selected:Bool
    }
    private var claudeMeta=[String:ClaudeMeta]()
    private var claudeOrder=[String]()
    private var overflow=false
    // Keep an explicit ceiling even for unusually large or malformed logs.
    // Do not display a partial sequence as a complete session.
    private static let limit=32_768
    private static let codexTags=["session_meta","turn_context","task_started","task_complete","turn_aborted",
                                  "token_count","compacted"].map{Data($0.utf8)}
    init(_ job:Job) {self.job=job}

    private func point(_ used:Int?,_ model:String?,_ limit:Int?,_ cache:CacheSample?,
                       explicit:TurnContext?=nil)->SessionPoint {
        var fill:Double?
        if let explicit {fill=Double(explicit.used)*100/Double(explicit.limit)}
        else if let used,used>0,let size=ModelContextWindow.limit(for:model,explicit:limit,used:used),used<=size {
            fill=Double(used)*100/Double(size)
        }
        defer {compacted=false}
        return SessionPoint(fill:fill,cache:cache,selected:chosen,compacted:compacted)
    }

    func accept(_ line:Data) {
        guard !overflow else {return}
        if max(points.count,steps.count,claudeMeta.count)>=Self.limit {overflow=true;return}
        if job.agent == .openAI {
            guard Self.codexTags.contains(where:{line.range(of:$0) != nil}),
                  let row=dict(line),let payload=row["payload"] as? JSON else {return}
            let type=row["type"] as? String,kind=payload["type"] as? String
            if type=="compacted" || (type=="event_msg" && kind=="context_compacted") {compacted=true;return}
            if kind != "token_count" {codexTurn.accept(row,payload)}
            guard type=="event_msg" else {return}
            if kind=="task_started" {
                meter.codex(line)
                chosen=meter.turn==job.id
            } else if kind=="token_count",let info=payload["info"] as? JSON {
                let last=CodexUsage(info["last_token_usage"])
                let limit=info["model_context_window"] as? Int
                // Only a new event creates a point. The cumulative delta
                // can span several calls and is never a context reading.
                meter.codex(line) { _,_,_,_ in
                    points.append(point(last?.total,codexTurn.model,limit,last?.cache,explicit:TurnContext.read(info)))
                }
            }
        } else if job.isClaudeCode,let row=dict(line) {
            if row["type"] as? String=="system",row["subtype"] as? String=="compact_boundary" {
                compacted=true;return
            }
            claude.accept(row)
            guard row["type"] as? String=="assistant",let message=row["message"] as? JSON,
                  let id=(message["id"] as? String).flatMap({$0.isEmpty ? nil:$0}) ??
                      (row["requestId"] as? String).map({"req:"+$0}),id.utf8.count<=200 else {return}
            let prior=claudeMeta[id]
            if prior==nil {claudeOrder.append(id)}
            let name=message["model"] as? String ?? prior?.model
            let limit=(message["context_window"] ?? row["context_window"]) as? Int ?? prior?.limit
            let observed=TurnContext.read(message) ?? TurnContext.read(row) ?? prior?.context
            claudeMeta[id]=ClaudeMeta(model:name,limit:limit,context:observed,
                                      compacted:compacted || prior?.compacted==true,selected:claude.start==job.start)
            compacted=false
        } else if job.isGravity,let row=dict(line),let index=row["step_index"] as? Int,index>=0 {
            if row["type"] as? String=="USER_INPUT" {
                chosen=Int(job.id.split(separator:":").last ?? "")==index
                return
            }
            guard row["type"] as? String=="PLANNER_RESPONSE",row["source"] as? String=="MODEL",
                  let at=unix(row["created_at"]) else {return}
            let sample=CodeActivityReader.gravityEvent(row,step:index,at:at)
            if sample==nil && steps[index] != nil {return}
            let cache=CacheSample.measured(sample?.hit,sample?.input)
            steps[index]=point(sample?.total,row["model"] as? String,row["context_window"] as? Int,cache,
                               explicit:TurnContext.read(row))
        } else if job.isGeminiCLI,let row=dict(line) {gemini(row)}
    }

    private func gemini(_ row:JSON) {
        guard let at=unix(row["timestamp"] ?? row["created_at"]) else {return}
        if row["type"] as? String=="user" {chosen=at==job.start;return}
        guard row["type"] as? String=="gemini" || (row["model"] as? String)?.hasPrefix("gemini-")==true else {return}
        let sample=TokenIndex.GeminiSample(row,at:at,headless:false)
        let id=(row["id"] as? String).flatMap{!$0.isEmpty && $0.utf8.count<=256 ? $0:nil} ?? String(at.timeIntervalSince1970)
        if chosen,let sample {
            geminiCalls[id]=ProviderEvent(id:id,date:at,total:sample.total,input:sample.split?.input,output:sample.split?.output,
                                         hit:sample.cache?.hit,miss:sample.cache?.miss)
        }
        let value=point(sample?.total,row["model"] as? String,row["context_window"] as? Int,sample?.cache,
                        explicit:TurnContext.read(row))
        if let index=positions[id] {points[index]=value}
        else {positions[id]=points.count;points.append(value)}
    }

    func geminiFile(_ file:URL,cancelled:()->Bool) {
        guard file.isFileURL,TokenIndex.geminiFile(file),file.standardizedFileURL.path==file.resolvingSymlinksInPath().path else {return}
        let fd=open(file.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else {return}
        defer {close(fd)}
        var s=stat()
        guard fstat(fd,&s)==0,s.st_mode & S_IFMT == S_IFREG,s.st_size>0,s.st_size<=16*1024*1024,
              let data=try? FileHandle(fileDescriptor:fd,closeOnDealloc:false).read(upToCount:Int(s.st_size)),
              !cancelled(),let rows=dict(data)?["messages"] as? [JSON] else {return}
        for row in rows {
            guard !cancelled() else {return}
            if points.count>=Self.limit {overflow=true;return}
            gemini(row)
        }
    }

    func finish()->[SessionPoint] {
        guard !overflow else {return []}
        if job.isClaudeCode {
            let calls=Dictionary(uniqueKeysWithValues:claude.calls.map{($0.id,$0)})
            return claudeOrder.compactMap { id in
                guard let meta=claudeMeta[id] else {return nil}
                let call=calls[id]
                chosen=call.map{$0.start==job.start} ?? meta.selected
                compacted=meta.compacted
                return point(call?.split==nil ? nil:call?.amount,meta.model,meta.limit,call?.cache,explicit:meta.context)
            }
        }
        if job.isGravity {return steps.keys.sorted().compactMap{steps[$0]}}
        return points
    }
}
