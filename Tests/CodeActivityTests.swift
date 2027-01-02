import Foundation
import SQLite3

enum CodeActivityTests {
    static func run(_ home:URL) {
        let now=Date(),ms=Int(now.timeIntervalSince1970*1000)-5000
        let since=now.addingTimeInterval(-6)
        func save(_ path:String,_ lines:[String])->URL {
            let file=home.appendingPathComponent(path)
            try! fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try! Data((lines.joined(separator:"\n")+"\n").utf8).write(to:file)
            return file
        }
        func append(_ url:URL,_ lines:[String],end:Bool=true) {
            let file=try! FileHandle(forWritingTo:url)
            try! file.seekToEnd()
            try! file.write(contentsOf:Data((lines.joined(separator:"\n")+(end ? "\n":"")).utf8))
            try! file.close()
        }
        func fixture(_ path:String,_ sql:String)->URL {
            let file=home.appendingPathComponent(path)
            try! fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            var db:OpaquePointer?
            precondition(sqlite3_open(file.path,&db)==SQLITE_OK)
            precondition(sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK)
            sqlite3_close(db)
            return file
        }
        let activity=CodeActivity(),reader=CodeActivityReader(home:home,agents:[.claude,.antigravity],since:since)
        var finished=[ResultEvent]()
        activity.changed={finished+=$0}
        reader.emit={activity.apply($0,now:now)}
        let user = #"{"type":"user","timestamp":\#(ms),"message":{"content":"PRIVATE"}}"#
        let ask = #"{"type":"assistant","timestamp":\#(ms+1),"message":{"stop_reason":"tool_use","id":"a","content":[{"type":"tool_use","name":"AskUserQuestion","id":"q"},{"type":"tool_use","name":"Agent","id":"spawn"}],"usage":{"input_tokens":11,"output_tokens":5,"cache_read_input_tokens":9}}}"#
        let result = #"{"type":"user","timestamp":\#(ms+2),"message":{"content":[{"type":"tool_result","tool_use_id":"q"}]}}"#
        let done = #"{"type":"assistant","timestamp":\#(ms+3),"message":{"stop_reason":"end_turn","id":"b","usage":{"input_tokens":6,"output_tokens":4,"cache_read_input_tokens":4}}}"#
        let old=user.replacingOccurrences(of:String(ms),with:String(ms-300_000))
        let cc=save(".claude/projects/a/main.jsonl",[old,user,ask,ask])
        let side=save(".claude/projects/a/subagents/agent-1.jsonl",[user,done])
        let stale=CodeActivityReader(home:home,agents:[.claude],since:now)
        stale.emit={_ in preconditionFailure("must not replay Claude Code")}
        stale.process([cc.path],now:now)
        reader.process([cc.path,cc.path,side.path],now:now)
        precondition(activity.jobs.count==1 && activity.jobs[0].questionID=="q")
        let job=activity.jobs[0]
        precondition(job.isClaudeCode && job.title.isEmpty && activity.tokens(job)==25)
        append(cc,[result])
        append(cc,[done],end:false)
        reader.process([cc.path],now:now)
        precondition(activity.jobs[0].questionID==nil && finished.isEmpty)
        append(cc,["",done])
        reader.process([cc.path],now:now)
        reader.process([cc.path],now:now)
        precondition(activity.jobs.isEmpty && finished.count==1 && finished[0].end == .done)
        precondition(activity.tokens(job)==39 && activity.detail(job)==TaskBreakdown(input:30,output:9,hit:13,miss:17,calls:2,children:1))
        precondition(TaskProjection.read(cc,job:job,total:39)==activity.detail(job))
        precondition(activity.merged(finished+finished).count==1)
        let session=UUID().uuidString
        let root=".gemini/antigravity/"
        let dir=root+"brain/"+session+"/.system_generated/logs/"
        let query = #"{"step_index":1,"type":"USER_INPUT","created_at":\#(ms)}"#
        let step = #"{"step_index":2,"type":"PLANNER_RESPONSE","source":"MODEL","created_at":\#(ms+2),"model":"gemini-3","status":"DONE","input_tokens":15,"cache_read_tokens":5,"output_tokens":8}"#
        let base=save(dir+"transcript.jsonl",[query,step,step])
        let mirror=save(dir+"transcript_full.jsonl",[query,step])
        let input=Date(timeIntervalSince1970:Double(ms)/1000)
        let iso=ISO8601DateFormatter()
        iso.formatOptions.insert(.withFractionalSeconds)
        let catalog=fixture(root+"conversation_summaries.db","""
            CREATE TABLE conversation_summaries(conversation_id TEXT,status TEXT,not_fully_idle INTEGER,last_user_input_time TEXT,last_modified_time TEXT,parent_conversation_id TEXT);
            INSERT INTO conversation_summaries VALUES('\(session)','CASCADE_RUN_STATUS_RUNNING',1,'\(iso.string(from:input))','\(iso.string(from:input.addingTimeInterval(1)))',NULL);
            """)
        reader.process([base.path,mirror.path],now:now)
        precondition(activity.jobs.count==1 && activity.jobs[0].agent == .antigravity && activity.jobs[0].isGravity && activity.tokens(activity.jobs[0])==28)
        _=fixture(root+"conversation_summaries.db","UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE',not_fully_idle=0")
        reader.process([catalog.path+"-wal",base.path],now:now)
        precondition(finished.count==2 && activity.jobs.isEmpty && activity.detail(finished[1].job)?.hit==5)
        precondition(TaskProjection.read(base,job:finished[1].job,total:28)==activity.detail(finished[1].job))
        let open=Job(id:"main",agent:.openAI,title:"",start:input,isCodex:true)
        let begin=#"{"type":"event_msg","payload":{"type":"task_started","turn_id":"main"}}"#
        let spawn=#"{"type":"event_msg","payload":{"type":"collab_agent_spawn_end","call_id":"c","new_agent_id":"child"}}"#
        let counts=#"{"type":"event_msg","timestamp":\#(ms),"payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":150,"output_tokens":20,"cached_input_tokens":130},"last_token_usage":{"input_tokens":50,"output_tokens":8,"cached_input_tokens":40}}}}"#
        let codex=save(".codex/sessions/rollout-x.jsonl",[begin.replacingOccurrences(of:"main",with:"first"),counts,begin,spawn,spawn,
            counts.replacingOccurrences(of:":150,",with:":200,").replacingOccurrences(of:":20,",with:":28,"),
            begin.replacingOccurrences(of:"main",with:"next"),counts])
        precondition(TaskProjection.read(codex,job:open,total:58)==TaskBreakdown(input:50,output:8,hit:40,miss:10,calls:1,children:1))
        precondition(TaskProjection.read(codex,job:open,total:100)==nil)
        let branch=save(".codex/sessions/rollout-child.jsonl",[begin,counts])
        let combined=TaskProjection.group([(codex,58),(branch,58),(branch,58)],job:open,total:116)
        precondition(combined==TaskBreakdown(input:100,output:16,hit:80,miss:20,calls:2,children:1))
        precondition(TaskProjection.group([(codex,58)],job:open,total:116)==nil)
        let rootID=UUID()
        let tagged=Job(id:"main",agent:.openAI,title:"",start:input,isCodex:true,threadID:rootID)
        let parent=save(".codex/sessions/rollout-"+rootID.uuidString.lowercased()+".jsonl",
                        [begin,spawn,spawn.replacingOccurrences(of:"call_id\":\"c",with:"call_id\":\"other"),counts])
        precondition(TaskProjection.group([(parent,58),(branch,58)],job:tagged,total:116)?.children==1)
        print("PASS matching parent and child ledgers count the same file once and reject partial totals")
        let buddy=ProviderTurnReader(home:home,enabled:[.tencent,.workbuddy],since:since)
        var changes=[ProviderTurn]()
        buddy.emit={changes.append($0)}
        let start = #"{"type":"message","role":"user","id":"u","sessionId":"s","timestamp":\#(ms)}"#
        let call = #"{"type":"function_call","name":"Agent","status":"completed","sessionId":"s","id":"tool","providerData":{"messageId":"tool","usage":{"input_tokens":3,"output_tokens":4,"cache_read_input_tokens":5}},"timestamp":\#(ms+1)}"#
        let bot = #"{"type":"message","role":"assistant","status":"completed","sessionId":"s","id":"ans","providerData":{"messageId":"ans","usage":{"input_tokens":8,"output_tokens":2,"cache_read_input_tokens":4}},"timestamp":\#(ms+2)}"#
        let end = #"{"type":"acp-terminal-state","stopReason":"end_turn","sessionId":"s","timestamp":\#(ms+3)}"#
        let work=save(".workbuddy/projects/test/s.jsonl",[start,call,call])
        _=fixture(".workbuddy/workbuddy.db","CREATE TABLE session_usage(session_id TEXT,used INTEGER,size INTEGER);INSERT INTO session_usage VALUES('s',100,500)")
        buddy.process([work.path,work.path],now:now)
        precondition(changes.count==1 && changes[0].state == .running && changes[0].tokens==12)
        append(work,[bot,end])
        let copy=save(".workbuddy-ai/projects/session/s.jsonl",[start,call,bot,end])
        buddy.process([work.path,copy.path],now:now)
        buddy.process([copy.path],now:now)
        buddy.process([work.path],now:now)
        precondition(changes.count==2)
        precondition(changes.last?.state == .done && changes.last?.tokens==26 && changes.last?.detail?.children==1)
        precondition(changes.last?.detail?.input==20 && changes.last?.detail?.hit==9)
        precondition(changes.last?.contextUsed==100 && changes.last?.contextLimit==500)
        let journal=ProviderJournal()
        journal.configure([.workbuddy:.local])
        for change in changes {_=journal.apply(change,source:.log,now:now)}
        precondition(journal.recent.count==1 && journal.recent[0].name=="WorkBuddy")

        // Phase 2: Claude Code PID session awareness + ghost turn retirement + Gemini CLI live tracking
        let sid="claude-pid-session-1"
        let pidData=Data(#"{"pid":42424,"sessionId":"\#(sid)","startedAt":\#(ms),"entrypoint":"claude-vscode"}trailing_garbage"#.utf8)
        let parsedPid=ClaudeSessionTracker.parse(pidData,filenamePID:42424)
        precondition(parsedPid?.pid==42424 && parsedPid?.sessionID==sid && parsedPid?.entrypoint=="claude-vscode")
        _=save(".claude/sessions/42424.json",[#"{"pid":42424,"sessionId":"\#(sid)","startedAt":\#(ms),"entrypoint":"cli"}"#])
        _=save(".claude/sessions/99999.json",[#"{"pid":99999,"sessionId":"dead-sid","startedAt":\#(ms)}"#])
        let liveSessions=ClaudeSessionTracker.scan(home:home) { pid,_ in pid==42424 }
        precondition(liveSessions.count==1 && liveSessions[0].sessionID==sid)
        let ccLive=save(".claude/projects/a/\(sid).jsonl",[user,ask])
        let ccAct=CodeActivity(),ccReader=CodeActivityReader(home:home,agents:[.claude,.gemini],since:since)
        ccReader.emit={ccAct.apply($0,now:now)}
        ccReader.process([ccLive.path],now:now)
        precondition(ccAct.jobs.count==1 && ccAct.jobs[0].isClaudeCode)
        ccAct.applyClaudeSessions(liveSessions,now:now)
        precondition(ccAct.jobs.count==1)
        // Once the tracked PID exits and >= 15s passes, the stuck turn is cleanly retired.
        ccAct.applyClaudeSessions([],now:now.addingTimeInterval(20))
        precondition(ccAct.jobs.isEmpty)
        let gFile=save(".gemini/tmp/proj/chats/session-live.jsonl",[
            #"{"type":"user","timestamp":\#(ms)}"#
        ])
        ccReader.process([gFile.path],now:now)
        precondition(ccAct.jobs.count==1 && ccAct.jobs[0].isGeminiCLI)
        append(gFile,[#"{"type":"gemini","timestamp":\#(ms+2000),"tokens":{"input":40,"output":20,"total":60}}"#])
        ccReader.process([gFile.path],now:now)
        precondition(ccAct.jobs.isEmpty)
        print("PASS Claude Code PID session tracking, dead-PID ghost retirement and Gemini CLI live turns")
        let other=save(".codebuddy/projects/test/s.jsonl",[start,bot,end.replacingOccurrences(of:"end_turn",with:"cancelled")])
        buddy.process([other.path],now:now)
        precondition(changes.last?.state == .cancelled)
        precondition(TurnContext(false,200)==nil && TurnContext(200,100)==nil)
        print("PASS Claude Code and Antigravity live states, open writes, deduplication, Buddy turns, tool counts, context and task detail")
        activity.stop()
    }
}
