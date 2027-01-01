import Foundation
import SQLite3

enum ProviderCompletionTests {
    static func run() {
        let home=URL(fileURLWithPath:fm.currentDirectoryPath)
            .appendingPathComponent("build/.turn-fixture-"+UUID().uuidString)
        defer {try? fm.removeItem(at:home)}
        CodeActivityTests.run(home.appendingPathComponent("clients"))
        func save(_ path:String,_ text:String)->String {
            let file=home.appendingPathComponent(path)
            try! fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try! Data(text.utf8).write(to:file)
            return file.path
        }
        let now=Date(),ms=Int(now.timeIntervalSince1970*1000)
        let reader=ProviderTurnReader(home:home,enabled:Set(ProviderID.allCases),since:now.addingTimeInterval(-3))
        var delivered=[ProviderID]()
        var others=[ProviderTurn.State]()
        reader.emit={turn in
            precondition(abs(now.timeIntervalSince(turn.at))<0.01)
            if turn.state == .done {delivered.append(turn.provider)} else {others.append(turn.state)}
        }
        let kimi = #"{"type":"turn.ended","time":\#(ms),"turnId":2,"agentId":"main","reason":"completed"}"#
        let qwen = #"{"type":"system","subtype":"branch_checkpoint","timestamp":\#(ms),"systemPayload":{"v":1,"assistantRecordUuid":"answer"}}"#
        let grok = #"{"params":{"_meta":{"agentTimestampMs":\#(ms)},"update":{"sessionUpdate":"turn_completed","stop_reason":"end_turn","prompt_id":"turn"}}}"#
        let header = #"{"type":"session","delegationDepth":0,"isSeeded":false}"#
        let deep = #"{"type":"turn/end","time":\#(ms),"data":{"turn":3,"reason":{"kind":"completed"}}}"#
        let paths=[
            save(".kimi-code/sessions/ws/one/agents/main/wire.jsonl",kimi+"\n"+kimi),
            save(".qwen/projects/ws/chats/session.jsonl",qwen),
            save(".grok/agent-host/sessions/ws/one/updates.jsonl",grok),
            save(".dsh/sessions/ws/a/session.v4.jsonl",header+"\n"+deep)
        ]
        let stale=ProviderTurnReader(home:home,enabled:Set(ProviderID.allCases),since:now)
        stale.emit={_ in preconditionFailure("must not replay history")}
        stale.process(paths,now:now)
        let errors=[
            save(".kimi-code/sessions/a/wire.jsonl",kimi.replacingOccurrences(of:"completed",with:"cancelled")),
            save(".kimi-code/sessions/b/wire.jsonl",kimi.replacingOccurrences(of:"completed",with:"failed")),
            save(".kimi-code/sessions/c/wire.jsonl",#"{"type":"usage.record"}"#),
            save(".kimi-code/sessions/d/wire.jsonl",kimi.replacingOccurrences(of:"\(ms)",with:"\(ms-9000)")),
            save(".kimi-code/sessions/e/agents/secondary/wire.jsonl",kimi),
            save(".qwen/projects/ws/chats/other.jsonl",qwen.replacingOccurrences(of:"system",with:"assistant")),
            save(".grok/sessions/project/b/updates.jsonl",grok.replacingOccurrences(of:"end_turn",with:"cancelled")),
            save(".grok/sessions/project/c/updates.jsonl",grok),
            save(".dsh/sessions/ws/b/session.v4.jsonl",header+"\n"+deep.replacingOccurrences(of:"completed",with:"aborted")),
            save(".dsh/sessions/ws/c/session.v4.jsonl",header.replacingOccurrences(of:"false",with:"true")+"\n"+deep),
            save(".dsh/sessions/ws/d/session.v4.jsonl.zstd",header+"\n"+deep)
        ]
        _=save(".grok/sessions/project/c/summary.json",#"{"session_kind":"subagent"}"#)
        let link=home.appendingPathComponent(".kimi-code/sessions/linked/wire.jsonl")
        try! fm.createDirectory(at:link.deletingLastPathComponent(),withIntermediateDirectories:true)
        try! fm.createSymbolicLink(atPath:link.path,withDestinationPath:paths[0])
        reader.process(errors+[link.path],now:now)
        precondition(delivered.isEmpty && others.contains(.failed) && others.contains(.cancelled))
        reader.process(paths,now:now)
        reader.process(paths,now:now)
        precondition(delivered.count==4 && Set(delivered)==[.kimi,.grok,.qwen,.deepseek])
        let desktop=ProviderTurnReader(home:home,enabled:[.kimi],since:now.addingTimeInterval(-3))
        var old=[ProviderTurn](),observed=[ProviderTurn]()
        desktop.history={old.append(contentsOf:$0)}
        desktop.emit={observed.append($0)}
        let clock=DateFormatter()
        clock.locale=Locale(identifier:"en_US_POSIX")
        clock.dateFormat="yyyy-MM-dd HH:mm:ss.SSS"
        func work(_ id:String,_ status:String?,_ at:Date,_ counts:String="null")->String {
            let name=status==nil ? "send_message":"segment_complete"
            let prefix="[\(clock.string(from:at))] [info]  \u{1b}[36m[VolcanoTracker]  track kimi_work_\(name): "
            let fields=#"{"app_memory_start_bytes":<redacted>,"segment_id":"\#(id)","segment_duration":5905,"finish_status":"\#(status ?? "")","total_tokens":\#(counts)}"#
            return prefix+fields+"\n"
        }
        let id=UUID().uuidString,historic=UUID().uuidString
        let priorTime=now.addingTimeInterval(-90000)
        let measured=UUID().uuidString
        let log=save("Library/Logs/kimi-desktop/main.log",
                     work(historic,"success",priorTime)+work(measured,"success",priorTime.addingTimeInterval(1)) +
                     work(measured,"success",priorTime.addingTimeInterval(1),"412"))
        desktop.seedKimi()
        desktop.seedKimi()
        precondition(observed.isEmpty && old.count==2 && old[0].state == .done && old[0].tokens==nil && old[1].tokens==412)
        precondition(abs(old[0].at.timeIntervalSince(old[0].start!)-5.905)<0.001)
        let journal=ProviderJournal()
        journal.configure([.kimi:.plan])
        precondition(journal.seed(old,source:.kimiWork,before:now))
        precondition(!journal.seed(old,source:.kimiWork,before:now))
        precondition(journal.recent.count==2 && journal.recent.first?.name=="Kimi Work")
        let out=try! FileHandle(forWritingTo:URL(fileURLWithPath:log))
        try! out.seekToEnd()
        func append(_ text:String) {
            try! out.write(contentsOf:Data(text.utf8))
            desktop.process([log,log],now:now)
        }
        let sent=work(id,nil,now.addingTimeInterval(-2)),done=work(id,"success",now)
        append(sent+String(done.dropLast(4)))
        precondition(observed.count==1 && observed[0].state == .running)
        append(String(done.suffix(4)))
        append(done+sent)
        precondition(observed.count==2 && observed.last?.state == .done && observed.last?.tokens==nil &&
                     observed[0].id==observed[1].id && observed[0].id.hasPrefix("kimi-work:"))
        append(work(id,"success",now,"780"))
        precondition(observed.count==3 && observed.last?.tokens==780)
        append(work(UUID().uuidString,"failed",now,"false"))
        precondition(observed.count==4 && observed.last?.state == .failed && observed.last?.tokens==nil)
        append(work(UUID().uuidString,"cancelled",now))
        precondition(observed.count==5 && observed.last?.state == .cancelled)
        append(work(UUID().uuidString,"unknown",now)+work("bad","success",now)+"untrusted "+work(UUID().uuidString,"success",now))
        desktop.process([save("Library/Logs/kimi-desktop/wire.jsonl",kimi)],now:now)
        precondition(observed.count==5 && old.count==2)
        try! out.close()
        let changes=observed.compactMap{journal.apply($0,source:.kimiWork,now:now)}
        precondition(changes.filter(\.notify).count==2 && journal.active.isEmpty && journal.recent.count==5)
        precondition(journal.recent.contains{$0.tokens==780 && $0.name=="Kimi Work"})
        print("PASS Kimi Work silent history, send, split writes, success, failure, missing and delayed counts, event validation")
        let db=save(".minimax/v2/sqlite/session-index.sqlite","")
        var raw:OpaquePointer?
        precondition(sqlite3_open(db,&raw)==SQLITE_OK)
        let sql="""
        CREATE TABLE local_runtime_sessions(session_id,session_kind,parent_session_id,visibility,updated_at_ms);
        INSERT INTO local_runtime_sessions VALUES('a','conversation',NULL,'visible',\(ms)),('b','task','a','visible',\(ms));
        CREATE TABLE local_runtime_turn_ingress(session_id,turn_id,source,status,completed_at_ms);
        INSERT INTO local_runtime_turn_ingress VALUES
          ('a','done','turn','completed',\(ms)),('b','sub','turn','completed',\(ms)),
          ('a','aborted','turn','aborted',\(ms)),('a','ab','turn','failed',\(ms)),
          ('a','summary','compaction','completed',\(ms));
        """
        precondition(sqlite3_exec(raw,sql,nil,nil,nil)==SQLITE_OK)
        sqlite3_close(raw)
        reader.process([db,db+"-wal"],now:now)
        reader.process([db+"-wal"],now:now)
        precondition(delivered.count==5 && delivered.last == .minimax)
        print("PASS provider turn success, subtask and cancellation filtering, no historical replay, duplicate suppression")
        if CommandLine.arguments.contains("--turn-watch") {
            let live=ProviderCompletion(home:home,environment:[:])
            var received=[ProviderID]()
            live.event={ turn in precondition(Thread.isMainThread && turn.state == .done);received.append(turn.provider) }
            live.watch([.kimi:.web,.grok:.web,.deepseek:.plan])
            RunLoop.main.run(until:Date().addingTimeInterval(0.25))
            func writeTurn(_ n:Int) {
                let at=Int(Date().timeIntervalSince1970*1000)
                _=save(".kimi-code/sessions/ws/\(n)/agents/main/wire.jsonl",kimi.replacingOccurrences(of:"\(ms)",with:"\(at)"))
                _=save(".grok/sessions/ws/live/updates.jsonl",grok.replacingOccurrences(of:"\(ms)",with:"\(at)"))
                _=save(".dsh/sessions/ws/live/session.v4.jsonl",header+"\n"+deep.replacingOccurrences(of:"\(ms)",with:"\(at)"))
                let writer=try! FileHandle(forWritingTo:URL(fileURLWithPath:log))
                try! writer.seekToEnd()
                try! writer.write(contentsOf:Data(work(UUID().uuidString,"success",Date()).utf8))
                try! writer.close()
            }
            writeTurn(1)
            RunLoop.main.run(until:Date().addingTimeInterval(2.4))
            precondition(received.filter{$0 == .kimi}.count==2 && received.count==4 &&
                         received.contains(.deepseek) && received.contains(.grok),
                         "Kimi Code, Kimi Work, Grok in web mode and DeepSeek Harness in API mode must each emit once")
            live.stop()
            writeTurn(2)
            RunLoop.main.run(until:Date().addingTimeInterval(1.5))
            precondition(received.count==4,"FSEvents must stop when disabled")
            print("PASS native FSEvents, main-queue delivery, desktop, web and API coexistence and stop")
        }
    }
}
