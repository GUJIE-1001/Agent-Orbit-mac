import Foundation
import Darwin

// The task feed is independent of the usage history. Read just the end of one
// changed file, coalescing partial updates before a snapshot reaches the UI.
enum CodeTurns {
    private typealias State = ProviderTurn.State

    private final class Turn {
        let id:String
        var start:Date?, at:Date, state:State = .running
        var pending=[(String,State)]()
        var resolved=Set<String>()
        var usage=[String:ProviderEvent]()
        var durations=[String:TimeInterval]()
        var total:Int?
        var context:TurnContext?
        var children=Set<String>()

        init(_ id:String,_ time:Date,start:Date?=nil) {
            self.id=id; self.start=start; at=time
        }
        func request(_ id:String,_ kind:State,at time:Date) {
            guard !state.ended,!resolved.contains(id),!pending.contains(where:{$0.0==id}) else {return}
            pending.append((id,kind))
            at=max(at,time)
        }
        func resolve(_ id:String,at time:Date) {
            resolved.insert(id)
            if let i=pending.firstIndex(where:{$0.0==id}) {
                pending.remove(at:i)
                at=max(at,time)
            }
        }
        func finish(_ result:State,at time:Date) {
            if state.ended {return}
            pending.removeAll()
            state=result; at=time
        }
        func add(_ sample:ProviderEvent?,duration:TimeInterval?=nil) {
            guard let sample else {return}
            // Repeated snapshots of one message count only its final usage.
            usage[sample.id]=sample
            if let duration,duration>=0.2,duration<=300 {durations[sample.id]=duration}
            if !state.ended {at=max(at,sample.date)}
        }
        func snapshot(_ provider:ProviderID,now:Date)->ProviderTurn {
            let amount=total ?? (usage.isEmpty ? nil:usage.values.reduce(0){$0+$1.total})
            // Grok only settles a whole turn. Its end time cannot date every
            // model request in that turn, so use it for detail, not tok/s.
            let outputs=usage.values.compactMap{row -> ProviderTurn.Output? in
                guard provider != .grok else {return nil}
                guard let count=row.output,count>0,now.timeIntervalSince(row.date)<10 else {return nil}
                return .init(id:row.id,at:row.date,count:count,duration:durations[row.id])
            }.sorted{$0.at==$1.at ? $0.id<$1.id:$0.at<$1.at}
            var detail=TaskBreakdown.summary(usage.values,total:amount,children:children.isEmpty ? nil:children.count)
            if provider == .grok {detail?.calls=nil}
            return ProviderTurn(provider:provider,id:id,start:start.flatMap{$0<=at ? $0:nil},
                                at:at,state:pending.first?.1 ?? state,tokens:amount,requestID:pending.first?.0,
                                outputs:Array(outputs.suffix(32)),contextUsed:context?.used,contextLimit:context?.limit,
                                detail:detail)
        }
    }

    static func read(_ provider:ProviderID,file:URL,now:Date)->[ProviderTurn] {
        guard file.isFileURL, file.standardizedFileURL.path==file.resolvingSymlinksInPath().path else {return []}
        let data:Data, turns:[Turn]
        switch provider {
        case .kimi:
            let parts=file.pathComponents
            guard file.lastPathComponent=="wire.jsonl",
                  !parts.contains("agents") || parts.suffix(3)==["agents","main","wire.jsonl"],
                  let bytes=readFile(file) else {return []}
            data=bytes
            turns=kimi(data,prefix:file.path,now:now)
        case .grok:
            let directory=file.deletingLastPathComponent()
            let summary=directory.appendingPathComponent("summary.json")
            guard ["updates.jsonl","usage.json"].contains(file.lastPathComponent) else {return []}
            if fm.fileExists(atPath:summary.path) {
                guard let metadata=readFile(summary,tail:false),let info=dict(metadata),
                      !(info["session_kind"] as? String ?? "").hasPrefix("subagent") else {return []}
            }
            guard let bytes=readFile(directory.appendingPathComponent("updates.jsonl")) else {return []}
            data=bytes
            turns=grok(data,directory:directory,now:now)
        case .qwen:
            guard file.pathExtension=="jsonl",file.deletingLastPathComponent().lastPathComponent=="chats",
                  let bytes=readFile(file) else {return []}
            data=bytes
            turns=qwen(data,prefix:file.path,now:now)
        case .tencent,.workbuddy:
            guard file.pathExtension=="jsonl",!file.pathComponents.contains("subagents"),
                  !file.lastPathComponent.hasPrefix("agent-"),let bytes=readFile(file) else {return []}
            turns=buddy(bytes,file:file,now:now)
        case .openclaw:
            guard file.pathExtension=="jsonl",let bytes=readFile(file) else {return []}
            turns=openclaw(bytes,prefix:file.deletingPathExtension().lastPathComponent,now:now)
        case .cursor:
            guard file.pathExtension=="jsonl",let bytes=readFile(file) else {return []}
            turns=cursor(bytes,prefix:file.deletingPathExtension().lastPathComponent,now:now)
        case .copilot:
            guard file.lastPathComponent=="events.jsonl",let bytes=readFile(file) else {return []}
            turns=copilot(bytes,session:file.deletingLastPathComponent().lastPathComponent,now:now)
        default:return []
        }
        return turns.sorted{$0.at==$1.at ? $0.id<$1.id:$0.at<$1.at}.suffix(32).map{$0.snapshot(provider,now:now)}
    }

    // CodeBuddy and WorkBuddy share a transcript protocol. User messages
    // delimit turns, while tool calls, text and reasoning are steps within one.
    private static func buddy(_ bytes:Data,file:URL,now:Date)->[Turn] {
        let paths=file.pathComponents
        let work=paths.contains(".workbuddy") || paths.contains(".workbuddy-ai") || paths.contains("WorkBuddy")
        guard work || paths.contains(".codebuddy") else {return []}
        let client=work ? "workbuddy":"codebuddy"
        let flags=["skipRun","isMeta","isCompactInternal","isSummary","isCompacted","isSubAgent"]
        let hidden=["<command-","<system-reminder","<teammate-message","<local-command-","<bash-","<cb_summary","<task-notification","<conversation_history_summary"]
        var rows=[String:Turn](),active:Turn?,lastSession:String?,reply:Date?
        func close(_ turn:Turn) {
            if let reply {turn.finish(.done,at:reply)}
        }
        for line in bytes.split(separator:10) {
            guard let row=dict(Data(line)),let type=row["type"] as? String,
                  let at=date(row["timestamp"],now:now),row["isSidechain"] as? Bool != true else {continue}
            let info=row["providerData"] as? JSON ?? [:]
            guard row["isSubAgent"] as? Bool != true,info["isSubAgent"] as? Bool != true else {continue}
            if type=="message",row["role"] as? String=="user" {
                guard !flags.contains(where:{info[$0] as? Bool==true || row[$0] as? Bool==true}) else {continue}
                let raw=row["content"] ?? (row["message"] as? JSON)?["content"]
                let txt=(raw as? String ?? (raw as? [JSON])?.first?["text"] as? String ?? "").prefix(128)
                let prefix=txt.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !hidden.contains(where:prefix.hasPrefix) else {continue}
                let session=identifier(row["sessionId"]) ?? file.deletingPathExtension().lastPathComponent
                let key=client+"#"+session+"#"+(identifier(row["id"]) ?? String(at.timeIntervalSince1970.bitPattern))
                if rows[key] != nil {continue}
                if let active {
                    close(active)
                    if !active.state.ended {active.finish(.cleared,at:at)}
                }
                let turn=Turn(key,at,start:at)
                active=turn;lastSession=session;rows[key]=turn;reply=nil
            }
            guard let turn=active,!turn.state.ended,at>=turn.at,
                  row["sessionId"]==nil || identifier(row["sessionId"])==lastSession else {continue}
            if let ctx=TurnContext.read(info) ?? TurnContext.read(row) {turn.context=ctx}
            switch type {
            case "turn-metrics","acp-terminal-state":
                let reason=(row["stopReason"] ?? row["stop_reason"] ?? info["stopReason"] ?? row["reason"]) as? String
                switch reason {
                case "cancelled","aborted","canceled":turn.finish(.cancelled,at:at)
                case "error","failed","refusal","max_tokens","max_turn_requests":turn.finish(.failed,at:at)
                default:turn.finish(.done,at:at)
                }
                reply=nil
            case "message","function_call":
                if type=="message",row["role"] as? String != "assistant" {continue}
                if let key=identifier(row["callId"] ?? row["call_id"] ?? row["id"]),type=="function_call" {
                    switch row["name"] as? String {
                    case "AskUserQuestion","ask_user_question":turn.request(key,.question,at:at)
                    case "Task","Agent","spawn_agent":turn.children.insert(key)
                    default:break
                    }
                }
                turn.add(LocalUsageIndex.buddy(row,client:client))
                turn.at=at
                let status=row["status"] as? String
                if status=="failed" || status=="cancelled" {turn.finish(status=="failed" ? .failed:.cancelled,at:at)}
                reply=type=="message" && status=="completed" ? at:nil
            case "reasoning","function_call_result":
                if let key=identifier(row["callId"] ?? row["call_id"]) {turn.resolve(key,at:at)}
                reply=nil
            default:break
            }
        }
        if let active {
            close(active)
            if work,let session=lastSession,let root=paths.lastIndex(where:{$0==".workbuddy" || $0==".workbuddy-ai" || $0=="WorkBuddy"}) {
                var dir=file
                for _ in paths.dropFirst(root+1) {dir.deleteLastPathComponent()}
                if let fresh=DatabaseTurns.buddyContext(dir.appendingPathComponent("workbuddy.db"),session:session) {active.context=fresh}
            }
        }
        return Array(rows.values)
    }

    private static func readFile(_ file:URL,tail:Bool=true)->Data? {
        let fd=open(file.path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {return nil}
        let input=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? input.close()}
        var st=stat()
        let cap=2*1024*1024
        guard fstat(fd,&st)==0, st.st_mode & S_IFMT == S_IFREG, st.st_size>0, tail || st.st_size<=cap else {return nil}
        do {
            if st.st_size>cap {try input.seek(toOffset:UInt64(st.st_size)-UInt64(cap))}
            guard let d=try input.read(upToCount:min(cap,Int(st.st_size))) else {return nil}
            return st.st_size>cap ? Data(d.drop(while:{$0 != 10})):d
        } catch {return nil}
    }
    private static func identifier(_ raw:Any?)->String? {
        guard let value=raw as? String,!value.isEmpty,value.utf8.count<=512 else {return nil}
        return value
    }
    private static func number(_ raw:Any?)->Int? {
        guard let value=raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
              let n=value as? Int,(0...1_000_000_000_000).contains(n) else {return nil}
        return n
    }
    private static func date(_ raw:Any?,now:Date)->Date? {
        guard let value=unix(raw),value.timeIntervalSince1970>=946684800,value.timeIntervalSince(now)<=2 else {return nil}
        return value
    }
    private static func start(_ elapsed:Any?,at time:Date)->Date? {
        guard let ms=number(elapsed),ms<=7*86400*1000 else {return nil}
        return time.addingTimeInterval(-Double(ms)/1000)
    }

    // Kimi Code v2 persists turn.prompt and turn.ended on the main wire.
    // Interaction events are separate from step events and can overlap.
    private static func kimi(_ bytes:Data,prefix:String,now:Date)->[Turn] {
        var rows=[Int:Turn](), active:Int?, ignored=Set<Int>()
        for line in bytes.split(separator:10) {
            guard let row=dict(Data(line)),row["agentId"] as? String=="main",let time=date(row["time"],now:now) else {continue}
            let n=number(row["turnId"])
            switch row["type"] as? String {
            case "turn.prompt":
                guard let n else {continue}
                if row["trigger"] as? String=="notify" {
                    ignored.insert(n); active=nil;continue
                }
                if rows[n]==nil {rows[n]=Turn(prefix+"#"+String(n),time,start:time)}
                active=n
            case "turn.cancel","turn.ended":
                guard row["target"] as? String != "queued",let i=n ?? active,!ignored.contains(i) else {continue}
                let state:State
                if row["type"] as? String=="turn.cancel" {state = .cancelled}
                else {
                    switch row["reason"] as? String {
                    case "completed":
                        guard row["promptIds"]==nil else {continue}
                        state=row["continuation"] as? String=="turn" ? .cleared:.done
                    case "failed","blocked":state = .failed
                    case "cancelled":state = .cancelled
                    default:continue
                    }
                }
                let turn=rows[i] ?? Turn(prefix+"#"+String(i),time,start:start(row["durationMs"],at:time))
                turn.finish(state,at:time)
                rows[i]=turn
                if active==i {active=nil}
            case "usage.record":
                guard row["usageScope"] as? String=="turn",let i=n ?? active else {continue}
                let sample=LocalUsageIndex.line(row,provider:.kimi)
                rows[i]?.add(sample)
                if let ctx=TurnContext.resolve(row,extra:row["usage"] as? JSON,used:sample?.total,model:sample?.model) {rows[i]?.context=ctx}
            case "interaction.request","interaction.resolved":
                guard let i=n ?? active,let turn=rows[i],let key=identifier(row["id"]) else {continue}
                if row["type"] as? String=="interaction.resolved" {turn.resolve(key,at:time)}
                else if row["kind"] as? String=="approval" {turn.request(key,.permission,at:time)}
                else if row["kind"] as? String=="question" {turn.request(key,.question,at:time)}
            default:break
            }
        }
        return Array(rows.values)
    }

    // Grok deliberately does not persist PendingInteraction/InteractionResolved.
    // Only TurnCompleted supplies an outcome. usage.json has no stop reason.
    private static func grok(_ bytes:Data,directory:URL,now:Date)->[Turn] {
        var rows=[String:Turn]()
        let needle=Data("turn_completed".utf8), prompt=Data("user_message_chunk".utf8)
        let started=Data("turnStartMs".utf8),tokens=Data("totalTokens".utf8),compact=Data("auto_compact_completed".utf8)
        var current:Int?
        for line in bytes.split(separator:10) {
            guard line.range(of:needle) != nil || line.range(of:prompt) != nil || line.range(of:started) != nil ||
                  line.range(of:compact) != nil || line.range(of:tokens) != nil,
                  let row=dict(Data(line)),let params=row["params"] as? JSON,
                  let update=params["update"] as? JSON,let kind=update["sessionUpdate"] as? String else {continue}
            let meta=params["_meta"] as? JSON
            if kind=="auto_compact_completed",let n=number(update["tokens_after"]) {current=n}
            else if let n=number(meta?["totalTokens"]),n>0 {current=n}
            guard let time=date(meta?["agentTimestampMs"] ?? row["timestamp"],now:now) else {continue}
            if kind=="turn_completed" {
                guard let key=identifier(update["prompt_id"]),let stop=update["stop_reason"] as? String else {continue}
                let state:State
                switch stop {
                case "cancelled":state = .cancelled
                case "error","rate_limit","max_tokens","max_turn_requests","refusal":state = .failed
                case "end_turn":state=identifier(update["error_kind"])==nil ? .done:.failed
                default:continue
                }
                let startTime=date(meta?["turnStartMs"],now:now) ?? start(update["elapsed_ms"],at:time)
                let turn=rows[key] ?? Turn(directory.path+"#"+key,time,start:startTime)
                turn.finish(state,at:time)
                turn.context=TurnContext.read(update) ?? TurnContext.read(meta ?? [:]) ?? turn.context
                if let usage=update["usage"] as? JSON,usage["usageIsIncomplete"] as? Bool != true,
                   let input=number(usage["inputTokens"]),let output=number(usage["outputTokens"]) {
                    turn.total=input+output
                    let hit=number(usage["cachedReadTokens"]).flatMap{$0<=input ? $0:nil}
                    turn.add(ProviderEvent(id:key,date:time,total:input+output,input:input,output:output,hit:hit,miss:hit.map{input-$0}))
                }
                rows[key]=turn
            } else if let key=identifier(meta?["promptId"]) {
                let explicit=date(meta?["turnStartMs"],now:now)
                guard kind=="user_message_chunk" || (explicit != nil && ["agent_message_chunk","agent_thought_chunk","tool_call"].contains(kind)) else {continue}
                if rows[key]==nil {rows[key]=Turn(directory.path+"#"+key,time,start:explicit ?? time)}
                if let ctx=TurnContext.read(meta ?? [:]) ?? TurnContext.read(update) {rows[key]?.context=ctx}
                if let turn=rows[key],!turn.state.ended {turn.at=max(turn.at,time)}
            }
        }
        // The latest context applies only to the current session. A compacted
        // count of zero supersedes a stale pre-compaction signals snapshot.
        if let latest=rows.values.max(by:{$0.at<$1.at}),now.timeIntervalSince(latest.at)<90,
           let raw=readFile(directory.appendingPathComponent("signals.json"),tail:false),let signals=dict(raw) {
            if let current {latest.context=TurnContext(current,signals["contextWindowTokens"] ?? latest.context?.limit)}
            else if latest.context==nil {latest.context=TurnContext.read(signals)}
        }
        // Only pair an otherwise unmetered completion if both files contain
        // exactly one entry at the same timestamp. Never infer task success.
        let missing=rows.values.filter{$0.state.ended && $0.total==nil}
        if !missing.isEmpty,let raw=readFile(directory.appendingPathComponent("usage.json"),tail:false),
           let samples=dict(raw)?["turns"] as? [JSON] {
            let valid=samples.filter{$0["usageIsIncomplete"] as? Bool != true}.compactMap(LocalUsageIndex.grokTurn)
            let counts=Dictionary(grouping:valid,by:{$0.date})
            let ended=Dictionary(grouping:rows.values.filter{$0.state.ended},by:{$0.at})
            for turn in missing where ended[turn.at]?.count==1 && counts[turn.at]?.count==1 {
                turn.add(counts[turn.at]?.first)
            }
        }
        return Array(rows.values)
    }

    // A resumed Qwen turn has a new daemonPromptId even when the visible
    // promptId is reused. A branch checkpoint and its turn_result describe
    // one outcome. Ignore tool outcomes as terminal signals for the task.
    private static func qwen(_ bytes:Data,prefix:String,now:Date)->[Turn] {
        var rows=[String:Turn](),aliases=[String:String](),messages=[String:String]()
        var active:String?,questions=Set<String>()
        for line in bytes.split(separator:10) {
            guard let row=dict(Data(line)), row["isSidechain"] as? Bool != true,row["agentId"]==nil,
                  row["agentRunId"]==nil,row["backgroundTurn"]==nil,
                  let type=row["type"] as? String else {continue}
            let subtype=row["subtype"] as? String
            if subtype=="parent_session" {return []}
            let payload=row["systemPayload"] as? JSON
            let time=date(row["timestamp"],now:now)
            let daemon=identifier(row["daemonPromptId"]),prompt=identifier(row["promptId"]),uuid=identifier(row["uuid"])
            let owner=daemon ?? prompt.flatMap{aliases[$0]} ?? active
            if (type=="user" && subtype==nil && (row["provenance"]==nil || row["provenance"] as? String=="real_user")) ||
               (type=="system" && subtype=="turn_attempt") {
                guard let key=daemon ?? prompt ?? uuid,let time else {continue}
                if rows[key]==nil {rows[key]=Turn(prefix+"#"+key,time,start:time)}
                if let prompt {aliases[prompt]=key}
                if let uuid {aliases[uuid]=key}
                active=key
            } else if type=="assistant",let owner,let turn=rows[owner],!turn.state.ended {
                if let uuid {messages[uuid]=owner}
                let sample=LocalUsageIndex.line(row,provider:.qwen)
                turn.add(sample)
                if let ctx=TurnContext.resolve(row,extra:row["usageMetadata"] as? JSON,used:sample?.total,model:sample?.model) {
                    turn.context=ctx
                }
                if let time {turn.at=max(turn.at,time)}
                for part in (row["message"] as? JSON)?["parts"] as? [JSON] ?? [] {
                    if let call=part["functionCall"] as? JSON,call["name"] as? String=="ask_user_question",
                       let id=identifier(call["id"]) {questions.insert(id)}
                }
            } else if type=="tool_result",let owner,let turn=rows[owner],let time {
                // Tool invocations alone do not prove the user was prompted.
                if let result=row["toolCallResult"] as? JSON,let id=identifier(result["callId"]) {
                    switch result["status"] as? String {
                    case "awaiting_approval":turn.request(id,questions.contains(id) ? .question:.permission,at:time)
                    case "executing","success","error","cancelled":turn.resolve(id,at:time)
                    default:break
                    }
                }
                for part in (row["message"] as? JSON)?["parts"] as? [JSON] ?? [] {
                    if let id=identifier((part["functionResponse"] as? JSON)?["id"]) {turn.resolve(id,at:time)}
                }
            } else if type=="system",subtype=="branch_checkpoint",let time,
                      number(payload?["v"])==1,let aid=identifier(payload?["assistantRecordUuid"]) {
                let key=messages[aid] ?? owner ?? aid
                let turn=rows[key] ?? Turn(prefix+"#"+key,time)
                turn.finish(.done,at:time)
                rows[key]=turn;messages[aid]=key
                if active==key {active=nil}
            } else if type=="system",subtype=="turn_result",let payload,
                      let ended=date(payload["endedAt"],now:now) ?? time,
                      let key=identifier(payload["promptId"]) ?? owner {
                let state:State
                switch payload["state"] as? String {
                case "completed":
                    switch payload["stopReason"] as? String {
                    case "cancelled":state = .cancelled
                    case "max_turn_requests","max_tokens","refusal","error":state = .failed
                    default:state = .done
                    }
                case "cancelled":state = .cancelled
                case "error":state = .failed
                default:continue
                }
                let target=rows[key] != nil ? key:(aliases[key] ?? prompt.flatMap{aliases[$0]} ?? key)
                let turn=rows[target] ?? Turn(prefix+"#"+target,ended)
                if let started=date(payload["startedAt"],now:now) {turn.start=started}
                turn.finish(state,at:ended)
                rows[target]=turn
                if active==target {active=nil}
            }
        }
        return Array(rows.values)
    }

    private static func openclaw(_ bytes:Data,prefix:String,now:Date)->[Turn] {
        var rows=[String:Turn](),active:Turn?,requestStart:Date?
        for line in bytes.split(separator:10) {
            guard let row=dict(Data(line)),let msg=row["message"] as? JSON,
                  let role=msg["role"] as? String,let at=date(row["timestamp"] ?? msg["timestamp"],now:now) else {continue}
            if role=="user" {
                let key="openclaw#\(prefix)#\(identifier(row["id"]) ?? String(at.timeIntervalSince1970.bitPattern))"
                if let prev=active,!prev.state.ended {prev.finish(.done,at:at)}
                let turn=Turn(key,at,start:at)
                rows[key]=turn;active=turn;requestStart=at
            } else if role=="toolResult" {
                requestStart=at
            } else if role=="assistant",let turn=active {
                let span=requestStart.map{at.timeIntervalSince($0)}
                let sample=LocalUsageIndex.line(row,provider:.openclaw)
                turn.add(sample,duration:span)
                if let ctx=TurnContext.resolve(row,extra:msg,used:sample?.total,model:sample?.model) {turn.context=ctx}
                requestStart=at
                let blocks=msg["content"] as? [JSON] ?? []
                let hasTool=blocks.contains{($0["type"] as? String)=="toolCall"}
                let stop=(msg["stopReason"] ?? msg["stop_reason"] ?? row["stopReason"]) as? String
                if stop=="error" || stop=="failed" {turn.finish(.failed,at:at)}
                else if stop=="cancelled" || stop=="aborted" {turn.finish(.cancelled,at:at)}
                else if !hasTool && (stop=="stop" || stop=="end_turn" || msg["usage"] != nil) {turn.finish(.done,at:at)}
            }
        }
        return Array(rows.values)
    }

    private static func cursor(_ bytes:Data,prefix:String,now:Date)->[Turn] {
        var rows=[String:Turn](),active:Turn?,requestStart:Date?
        for line in bytes.split(separator:10) {
            guard let row=dict(Data(line)),let at=date(row["timestamp"] ?? row["createdAt"],now:now) else {continue}
            let msg=row["message"] as? JSON
            let role=(msg?["role"] ?? row["role"]) as? String
            if role=="user" {
                let key="cursor#\(prefix)#\(identifier(row["id"] ?? row["turnId"]) ?? String(at.timeIntervalSince1970.bitPattern))"
                if let prev=active,!prev.state.ended {prev.finish(.done,at:at)}
                let turn=Turn(key,at,start:at)
                rows[key]=turn;active=turn;requestStart=at
            } else if role=="tool" || role=="toolResult" {
                requestStart=at
            } else if role=="assistant" || row["usage"] != nil || row["tokenUsage"] != nil {
                let turn=active ?? Turn("cursor#\(prefix)#\(String(at.timeIntervalSince1970.bitPattern))",at,start:requestStart ?? at)
                rows[turn.id]=turn;active=turn
                let span=requestStart.map{at.timeIntervalSince($0)}
                let sample=LocalUsageIndex.line(row,provider:.cursor)
                turn.add(sample,duration:span)
                if let ctx=TurnContext.resolve(row,extra:msg,used:sample?.total,model:sample?.model) {turn.context=ctx}
                requestStart=at
                let status=(row["status"] ?? msg?["stop_reason"]) as? String
                if status=="error" || status=="failed" {turn.finish(.failed,at:at)}
                else if status=="cancelled" || status=="aborted" {turn.finish(.cancelled,at:at)}
                else if status=="completed" || status=="end_turn" || status=="stop" {turn.finish(.done,at:at)}
            }
        }
        return Array(rows.values)
    }

    private static func copilot(_ bytes:Data,session:String,now:Date)->[Turn] {
        var rows=[String:Turn](),active:Turn?,requestStart:Date?
        for line in bytes.split(separator:10) {
            guard let row=dict(Data(line)),let kind=row["type"] as? String,
                  let at=date(row["timestamp"],now:now) else {continue}
            if kind=="user.message" || kind=="turn.started" {
                let key="copilot#\(session)#\(identifier(row["id"]) ?? String(at.timeIntervalSince1970.bitPattern))"
                if let prev=active,!prev.state.ended {prev.finish(.done,at:at)}
                let turn=Turn(key,at,start:at)
                rows[key]=turn;active=turn;requestStart=at
            } else if kind=="tool.result" {
                requestStart=at
            } else if kind=="session.shutdown" {
                if let turn=active,!turn.state.ended {turn.finish(.done,at:at)}
                active=nil
            } else if kind=="session.usage_info" {
                if let turn=active,let ctx=TurnContext.read(row["data"] as? JSON ?? row) {
                    turn.context=ctx
                    turn.at=max(turn.at,at)
                }
            } else {
                let events=LocalUsageIndex.copilotLine(row,session:session).filter{!$0.id.hasPrefix("local:copilot-summary:")}
                if !events.isEmpty {
                    let turn=active ?? Turn("copilot#\(session)#\(String(at.timeIntervalSince1970.bitPattern))",at,start:requestStart ?? at)
                    rows[turn.id]=turn;active=turn
                    let span=requestStart.map{at.timeIntervalSince($0)}
                    for e in events {turn.add(e,duration:span)}
                    if let last=events.last,let ctx=TurnContext.resolve(row,extra:row["data"] as? JSON,used:last.total,model:last.model) {
                        turn.context=ctx
                    }
                    requestStart=at
                    if kind=="assistant.message" || kind=="turn.completed" {turn.finish(.done,at:at)}
                }
            }
        }
        return Array(rows.values)
    }
}
