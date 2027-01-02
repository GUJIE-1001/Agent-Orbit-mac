import Foundation
import SQLite3

enum LocalUsageTests {
    static func run() {
        let root=URL(fileURLWithPath:fm.currentDirectoryPath)
            .appendingPathComponent("build/local-usage-tests-"+UUID().uuidString)
        defer {try? fm.removeItem(at:root)}
        let index=LocalUsageIndex(root:root)
        func save(_ path:String,_ text:String) {
            let url=root.appendingPathComponent(path)
            try! fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try! Data(text.utf8).write(to:url)
        }
        func database(_ path:String,_ sql:String) {
            let url=root.appendingPathComponent(path)
            try! fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            var db:OpaquePointer?
            precondition(sqlite3_open(url.path,&db)==SQLITE_OK)
            defer {sqlite3_close(db)}
            precondition(sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK)
        }
        for id in ProviderID.allCases {precondition(index.read(id).isEmpty)}

        // Grok: inherited turns recur in usage.json, helpers are included
        // in parent totals. Never count session aggregates or context gauges.
        let first=#"{"turnNumber":1,"endedAt":"2026-03-10T00:01:02.113Z","inputTokens":100,"cachedReadTokens":75,"outputTokens":9,"reasoningTokens":7,"totalTokens":109,"primaryModelId":"grok-4","modelUsage":{"grok-4":{"inputTokens":100,"outputTokens":9}}}"#
        let second=#"{"turnNumber":2,"endedAt":"2026-03-10T00:02:02Z","inputTokens":120,"outputTokens":22}"#
        save(".grok/sessions/project/a/usage.json","{\"session\":\(first),\"turns\":[\(first)]}")
        save(".grok/sessions/project/a/updates.jsonl",#"{"params":{"_meta":{"agentTimestampMs":1760000000000},"update":{"sessionUpdate":"turn_completed","usage":{"inputTokens":999,"outputTokens":1}}}}"#+"\n")
        save(".grok/sessions/project/b/usage.json","{\"turns\":[\(first),\(second)]}")
        save(".grok/sessions/project/c/summary.json",#"{"session_kind":"subagent"}"#)
        save(".grok/sessions/project/c/usage.json",#"{"turns":[{"inputTokens":44,"outputTokens":2,"endedAt":"2026-03-10T01:02:02Z"}]}"#)
        let grok=index.read(.grok)
        precondition(grok.count==2 && grok[0].total==109 && grok[0].hit==75 && grok[0].miss==25 && grok[1].hit==nil)
        precondition(grok==index.read(.grok))
        save(".grok/sessions/project/d/updates.jsonl",#"{"params":{"_meta":{"agentTimestampMs":1760000000000},"update":{"sessionUpdate":"turn_completed","usage":{"inputTokens":8,"outputTokens":1}}}}"#+"\n")
        precondition(index.read(.grok).first?.total==9)
        let infer = #"{"msg":"shell.turn.inference_done","sid":"test","ts":1770000000000,"ctx":{"loop_index":1,"prompt_tokens":50,"cached_prompt_tokens":35,"completion_tokens":9,"reasoning_tokens":8}}"#
        save("grok-demo/logs/unified.jsonl",infer+"\n"+infer)
        let g=LocalUsageIndex(root:root,environment:["GROK_HOME":root.appendingPathComponent("grok-demo").path])
        precondition(g.read(.grok).map(\.total)==[59] && g.read(.grok).first?.hit==35)
        let usagePath="grok-demo/agent-host/sessions/test/usage.json"
        let full = #"{"updatedAt":1770000001000,"sessionId":"test","session":{"inputTokens":90,"cachedReadTokens":75,"outputTokens":10},"turns":[]}"#
        save(usagePath,full)
        precondition(g.read(.grok).map(\.total)==[100])
        save(usagePath,full.replacingOccurrences(of:"[]",with:#"[{"completed_at":1770000000000,"inputTokens":50,"cachedReadTokens":35,"outputTokens":9}]"#))
        precondition(g.read(.grok).map(\.total)==[59,41] && g.read(.grok).last?.hit==40)

        // Kimi Code: only charge explicit usage records. Append completes a
        // previously torn tail, truncation does not leave cached usage.
        let wire=".kimi-code/sessions/ws/secret/agents/main/wire.jsonl"
        let turn=#"{"type":"usage.record","time":1770000000020,"usageScope":"turn","model":"kimi-code/kimi-for-coding","usage":{"inputOther":12,"inputCacheRead":75,"inputCacheCreation":13,"output":6}}"#
        let turn2=turn.replacingOccurrences(of:"0020",with:"0021")
        save(wire,turn+"\n"+turn.replacingOccurrences(of:"turn",with:"unknown")+"\n"+String(turn2.dropLast(4)))
        let kimi=index.read(.kimi)
        precondition(kimi.count==1 && kimi[0].input==100 && kimi[0].miss==25 && kimi[0].total==106)
        precondition(!kimi[0].id.contains("secret") && kimi[0].model=="kimi-for-coding")
        let stream=try! FileHandle(forWritingTo:root.appendingPathComponent(wire))
        _=try! stream.seekToEnd()
        try! stream.write(contentsOf:Data((String(turn2.suffix(4))+"\n").utf8))
        try! stream.close()
        precondition(index.read(.kimi).count==2)
        save(wire,"bad\n")
        precondition(index.read(.kimi).isEmpty)
        let old=#"{"timestamp":1770000000.134,"message":{"type":"StatusUpdate","payload":{"message_id":"sensitive-id","token_usage":{"input_other":6,"input_cache_read":24,"output":30}}}}"#
        save(".kimi/sessions/group/abc/wire.jsonl",old+"\n"+old+"\n")
        let legacy=index.read(.kimi)
        precondition(legacy.count==1 && legacy[0].total==60 && !legacy[0].id.contains("sensitive-id"))
        let work="Library/Application Support/kimi-desktop/daimon-share/daimon/runtime/kimi-code/home/sessions/a/b/agents/main/wire.jsonl"
        let workLine = #"{"type":"usage.record","time":1770000000024,"usageScope":"turn","usage":{"input_cache_read":16,"input_cache_creation":2,"output":8}}"#
        save(work,workLine+"\n"+workLine)
        let desktop=index.read(.kimi).filter{$0.model=="kimi-work"}
        precondition(desktop.count==1 && desktop.first?.total==26 && desktop.first?.hit==16)
        save(wire,turn.replacingOccurrences(of:"turn",with:"session")+"\n"+turn2.replacingOccurrences(of:"turn",with:"prediction"))
        precondition(index.read(.kimi).map(\.total).sorted()==[26,60,106,106])

        // Qwen: reported total includes reasoning already. Ignore symlinks.
        let qwen=#"{"type":"assistant","uuid":"q1","timestamp":"2026-03-01T04:05:06Z","usageMetadata":{"promptTokenCount":50,"cachedContentTokenCount":45,"candidatesTokenCount":7,"thoughtsTokenCount":2,"totalTokenCount":57}}"#
        let chats=".qwen/projects/demo/chats/"
        save(chats+"a.jsonl",qwen.replacingOccurrences(of:"assistant",with:"user")+"\n"+qwen)
        precondition(index.read(.qwen).count==1)
        save(chats+"b.jsonl",qwen+"\n")
        save("unrelated.jsonl",qwen.replacingOccurrences(of:"q1",with:"q2")+"\n")
        try! fm.createSymbolicLink(at:root.appendingPathComponent(chats+"link.jsonl"),withDestinationURL:root.appendingPathComponent("unrelated.jsonl"))
        let q=index.read(.qwen)
        precondition(q.count==1 && q[0].input==50 && q[0].output==7 && q[0].hit==45 && q[0].miss==5)
        save(chats+"c.jsonl",qwen.replacingOccurrences(of:"q1",with:"q3").replacingOccurrences(of:":57",with:":0"))
        precondition(index.read(.qwen).map(\.total)==[57,57])

        // A DSH checkpoint is replaced in place and has no per-turn dates.
        let dsh=".dsh/storages/session_projcache/sessions/a.json"
        let projection=#"{"version":7,"record":{"identity":{"createdAt":1760000000000},"rows":{"sessionListMetadata":{"val":{"lastPromptAt":1770000000000}},"modelSelection":{"val":{"lastUsed":{"model":"deepseek-v4-flash"}}},"tokenUsage":{"val":{"totals":{"uncachedInputTokens":30,"cacheReadTokens":70,"cacheWriteTokens":0,"outputTokens":9}}}}}}"#
        save(dsh,projection)
        let sample=index.read(.deepseek)
        precondition(sample.count==1 && sample[0].total==109 && sample[0].date.timeIntervalSince1970==1770000000)
        save(dsh,projection.replacingOccurrences(of:"70,",with:"170,"))
        let revised=index.read(.deepseek)
        precondition(revised.count==1 && revised[0].id==sample[0].id && revised[0].hit==170 && revised[0].miss==30)

        // The raw timeline and projection are alternate views of one session.
        // Same total: restore each day once, even with multiple log formats.
        let session=".dsh/sessions/project/a/session.v4.jsonl"
        let lines=[
            #"{"type":"session","delegationDepth":0,"isSeeded":false}"#,
            #"{"type":"turn/start","time":1760000000000,"data":{"turn":1}}"#,
            #"{"type":"assistant/message","time":1760000001000,"data":{"turn":1,"usage":{"inputTokens":3,"cacheWriteTokens":7,"outputTokens":5,"totalTokens":15}}}"#,
            #"{"type":"turn/end","time":1760000002000,"data":{"turn":1,"reason":{"kind":"completed"}}}"#,
            #"{"type":"turn/start","time":1770000000000,"data":{"turn":2}}"#,
            #"{"type":"assistant/message","time":1770000001000,"data":{"turn":2,"usage":{"inputTokens":20,"cacheReadTokens":170,"outputTokens":4,"totalTokens":194}}}"#,
            #"{"type":"turn/end","time":1770000002000,"data":{"turn":2,"reason":{"kind":"completed"}}}"#,
            #"{"type":"turn/start","time":1770000003000,"data":{"turn":3}}"#,
            #"{"type":"turn/end","time":1770000004000,"data":{"turn":3,"reason":{"kind":"error"}}}"#
        ].joined(separator:"\n")
        save(session,lines)
        save(".dsh/sessions/project/a/session.jsonl",lines)
        let timeline=index.read(.deepseek)
        precondition(timeline.map(\.total)==[15,194] && timeline.map(\.hit)==[0,170])
        precondition(timeline.map(\.miss)==[10,20] && ProviderEvent.buckets(timeline).count==2)
        precondition(index.deepSeekHistory().map(\.tokens)==[nil,194,15] && index.deepSeekHistory().first?.state == .failed)
        save(dsh,projection.replacingOccurrences(of:"70,",with:"180,"))
        precondition(index.read(.deepseek).map(\.total)==[219])
        save(dsh,"{}")
        precondition(index.read(.deepseek)==timeline)
        save(session,"not JSON")
        save(".dsh/sessions/project/a/session.jsonl",lines.replacingOccurrences(of:"false",with:"true"))
        precondition(index.read(.deepseek).isEmpty && index.deepSeekHistory().isEmpty)

        save(".minimax/v2/sessions/a/messages.jsonl",#"{"message":{"id":"m1","role":"assistant","timestamp":1770000000000,"usage":{"input":1,"cacheRead":2,"cacheWrite":3,"output":4}}}"#+"\n")
        precondition(index.read(.minimax).first?.total==10)
        let mini=".minimax/v2/sqlite/runtime-state.sqlite"
        database(mini,"""
            CREATE TABLE local_runtime_message_rows(msg_id,created_at_ms,data_json);
            INSERT INTO local_runtime_message_rows VALUES('same',1770000000000,'{"usage":{"input_tokens":8,"output_tokens":5,"cache_read":90,"cache_write":2}}');
            INSERT INTO local_runtime_message_rows SELECT * FROM local_runtime_message_rows;
            """)
        precondition(index.read(.minimax).count==1 && index.read(.minimax).first?.total==105)
        database(mini,"""
            CREATE TABLE local_runtime_token_usage(id,ts,model,input_tokens,output_tokens,cache_read_tokens,cache_write_tokens);
            INSERT INTO local_runtime_token_usage VALUES(1,1770000000000,'MiniMax-M3',10,7,80,10);
            """)
        let mm=index.read(.minimax)
        precondition(mm.count==1 && mm[0].input==100 && mm[0].hit==80 && mm[0].miss==20 && mm[0].total==107)
        let history=".mavis-dev/v2/sessions/2026/01/01/example/"
        let archived = #"{"message_id":"old","message":{"role":"assistant","timestamp":1770000001000,"usage":{"input":10,"cacheRead":40,"output":5,"reasoning":3}}}"#
        let advisor = #"{"message_id":"advisor","message":{"role":"toolResult","toolName":"advisor","timestamp":1770000002000,"details":{"inputTokens":15,"outputTokens":4,"modelId":"mini"}}}"#
        save(history+"snapshots/g1--archive.jsonl",archived+"\n"+advisor)
        save(history+"messages.jsonl",archived)
        try! fm.createSymbolicLink(at:root.appendingPathComponent(".mavis"),withDestinationURL:root.appendingPathComponent(".mavis-dev"))
        precondition(index.read(.minimax).map(\.total)==[107,55,19])
        let mv=LocalUsageIndex(root:root,environment:["MAVIS_DATA_DIR":root.appendingPathComponent(".mavis-dev").path])
        precondition(mv.read(.minimax).map(\.total)==[55,19] && mv.read(.minimax).first?.hit==40)

        save(".zcode/projects/test/a.jsonl",#"{"role":"assistant","timestamp":"2026-03-10T00:02:02Z","usage":{"prompt_tokens":60,"completion_tokens":12,"prompt_tokens_details":{"cached_tokens":45}}}"#)
        precondition(index.read(.glm).first?.miss==15)
        save(".zcode/projects/test/b.jsonl",#"{"role":"assistant","timestamp":1770000000000,"usage":{},"token_usage":{"input":10,"cache_read":50,"cache_write":5,"output":8,"reasoning":4,"total":77}}"#)
        precondition(index.read(.glm).first?.total==77 && index.read(.glm).first?.hit==50)
        database(".zcode/cli/db/db.sqlite","""
            CREATE TABLE model_usage(id,started_at,completed_at,model_id,input_tokens,output_tokens,cache_read_input_tokens);
            INSERT INTO model_usage VALUES('usage-id',1770000000000,null,'glm-5',125,10,75);
            INSERT INTO model_usage VALUES('invalid',1770000000000,null,'glm-5',5,4,125);
            """)
        let glm=index.read(.glm)
        precondition(glm.count==1 && glm[0].total==135 && glm[0].miss==50)
        database(".zcode/cli/db/db.sqlite","""
            DELETE FROM model_usage;
            ALTER TABLE model_usage ADD COLUMN cache_creation_input_tokens;
            ALTER TABLE model_usage ADD COLUMN reasoning_tokens;
            ALTER TABLE model_usage ADD COLUMN computed_total_tokens;
            INSERT INTO model_usage VALUES('inc',1770000000000,null,'glm-5',60,10,50,5,4,70);
            INSERT INTO model_usage VALUES('split',1770000001000,null,'glm-5',5,6,50,5,4,70);
            """)
        precondition(index.read(.glm).map(\.total)==[70,70] && index.read(.glm).map(\.hit)==[50,50])
        let cb = #"{"type":"message","role":"assistant","timestamp":1770000000000,"sessionId":"a","providerData":{"messageId":"m","model":"glm-5"},"message":{"usage":{"input_tokens":60,"output_tokens":10,"cache_read_input_tokens":50,"total_tokens":70}}}"#
        let ext="Library/Application Support/CodeBuddyExtension/Logs/ide.log"
        let report = #" [info] [AgentReporter] [agent] Agent execution successful with usage: {"inputTokens":90,"cacheMissTokens":20,"cacheTokens":70,"outputTokens":12,"totalTokens":102}"#
        save(ext,"[2026/1/1 13:15:12.100]"+report+"\n2026-01-01 13:15:12.102"+report)
        precondition(index.read(.tencent).map(\.total)==[102] && index.read(.tencent).first?.miss==20)
        save(".codebuddy/projects/sample/a.jsonl",cb+"\n"+cb+"\n"+cb.replacingOccurrences(of:"assistant",with:"user"))
        database(".workbuddy/workbuddy.db","""
            CREATE TABLE session_usage(session_id,used,updated_at);
            INSERT INTO session_usage VALUES('demo',2000,1770000001000);
            """)
        let legacyBuddy=index.read(.workbuddy)
        precondition(legacyBuddy.map(\.total)==[2000] && legacyBuddy[0].input==nil)
        precondition(index.read(.tencent).map(\.total)==[70] && index.read(.tencent)[0].miss==10)
        let wb = #"{"type":"function_call","status":"completed","timestamp":1770000001000,"sessionId":"a","providerData":{"messageId":"m","requestModelId":"mini","rawUsage":{"prompt_tokens":9,"prompt_cache_hit_tokens":6,"completion_tokens":2,"total_tokens":11}}}"#
        save(".workbuddy-ai/projects/sample/a.jsonl",wb+"\n"+wb.replacingOccurrences(of:"completed",with:"pending").replacingOccurrences(of:"1770000001000",with:"1770000002000"))
        save(".workbuddy/projects/sample/a.jsonl",wb)
        let detailed=index.read(.workbuddy)
        precondition(detailed.map(\.total)==[11] && detailed.map(\.hit)==[6] && detailed.map(\.model)==["mini"])
        precondition(detailed==LocalUsageIndex(root:root).read(.workbuddy))
        precondition(LocalUsageIndex.event("demo",id:nil,at:1770000000000,model:nil,input:true,output:1,read:nil)==nil)
        precondition(LocalUsageIndex.event("demo",id:nil,at:1770000000000,model:nil,input:-1,output:10,read:nil)==nil)

        // Phase 2: Hermes, OpenClaw, OpenCode, Cursor, Copilot + Provider Deleted-Session Retention
        database(".hermes/state.db","""
            CREATE TABLE session_model_usage(session_id TEXT,model TEXT,task TEXT,input_tokens INTEGER,output_tokens INTEGER,cache_read_tokens INTEGER,cache_write_tokens INTEGER,first_seen REAL,last_seen REAL);
            INSERT INTO session_model_usage VALUES('s1','claude-sonnet','main_chat',100,40,300,20,1770000000.5,1770000010.5);
            """)
        let hermes=index.read(.hermes)
        precondition(hermes.count==1 && hermes[0].input==420 && hermes[0].output==40 && hermes[0].hit==300 && hermes[0].total==460)

        save(".openclaw/agents/main/sessions/run1.jsonl",
             #"{"type":"message","id":"oc-1","timestamp":"2026-03-10T01:00:00Z","message":{"role":"assistant","model":"claude-4","usage":{"input":120,"output":30,"cacheRead":80,"cacheWrite":0,"totalTokens":230}}}"#)
        let claw=index.read(.openclaw)
        precondition(claw.count==1 && claw[0].total==230 && claw[0].hit==80 && claw[0].output==30)

        database(".local/share/opencode/opencode.db","""
            CREATE TABLE message(id TEXT PRIMARY KEY,session_id TEXT,time_created INTEGER,time_updated INTEGER,data TEXT);
            INSERT INTO message VALUES('m1','s1',1770000000000,1770000005000,'{"role":"assistant","modelID":"qwen-coder","tokens":{"total":520,"input":400,"output":120,"reasoning":0,"cache":{"read":100,"write":0}},"time":{"created":1770000000000,"completed":1770000005000}}');
            """)
        let oc=index.read(.opencode)
        precondition(oc.count==1 && oc[0].total==520 && oc[0].input==400 && oc[0].output==120 && oc[0].hit==100)

        save(".cursor/projects/demo/agent-transcripts/t1.jsonl",
             #"{"id":"cur-1","role":"assistant","model":"claude-sonnet","timestamp":1770000000000,"usage":{"inputTokens":200,"outputTokens":50,"cacheReadTokens":120,"totalTokens":250}}"#)
        let cur=index.read(.cursor)
        precondition(cur.count==1 && cur[0].total==250 && cur[0].hit==120 && cur[0].output==50)

        let copilotTurn = #"{"type":"assistant.message","id":"cp-1","timestamp":"2026-03-10T02:00:00Z","data":{"model":"gpt-5","usage":{"inputTokens":500,"outputTokens":100,"cacheReadTokens":200,"totalTokens":600}}}"#
        let copilotShutdown = #"{"type":"session.shutdown","timestamp":"2026-03-10T02:01:00Z","data":{"modelMetrics":{"gpt-5":{"usage":{"inputTokens":500,"outputTokens":100,"cacheReadTokens":200,"totalTokens":600}}}}}"#
        save(".copilot/session-state/sess-detailed/events.jsonl",copilotTurn+"\n"+copilotShutdown)
        save(".copilot/session-state/sess-summary/events.jsonl",copilotShutdown)
        let cp=index.read(.copilot)
        precondition(cp.count==2 && cp.map(\.total).reduce(0,+)==1200)

        // Verify deleted provider session retention with archive file
        let pArchive=root.appendingPathComponent("provider-archive.plist")
        let archIdx=LocalUsageIndex(root:root,archive:pArchive)
        precondition(archIdx.read(.openclaw).map(\.total)==[230])
        try! fm.removeItem(at:root.appendingPathComponent(".openclaw/agents/main/sessions/run1.jsonl"))
        precondition(archIdx.read(.openclaw).map(\.total)==[230])
        let restartedArch=LocalUsageIndex(root:root,archive:pArchive)
        precondition(restartedArch.read(.openclaw).map(\.total)==[230])
        print("Local usage fixtures passed")
    }
}
