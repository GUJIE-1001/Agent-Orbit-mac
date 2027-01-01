import Foundation
import SQLite3

enum DatabaseTurnsTests {
    // A long wait after a settlement must not shift usage into turn/end's
    // hour. A second settlement of the same size is still an independent call.
    static func checkSettlementHours(_ log:URL,header:String) {
        let day=Calendar.current.startOfDay(for:Date(timeIntervalSince1970:1736337600))
        let start=Int(day.timeIntervalSince1970)
        for boundary in [start,start+12*3600] {
            func history(second:Bool)->DatabaseTurns.HarnessHistory {
                var lines=[header,
                    #"{"type":"turn/start","time":\#(boundary-30),"data":{"turn":1}}"#,
                    #"{"type":"assistant/message","time":\#(boundary-2),"data":{"turn":1,"usage":{"inputTokens":200,"cacheReadTokens":600,"outputTokens":100,"totalTokens":900}}}"#]
                if second {
                    lines.append(#"{"type":"assistant/attempt","time":\#(boundary+60),"data":{"turn":1,"stream":[{"type":"chunk","chunk":{"type":"usage","usage":{"inputTokens":200,"cacheReadTokens":600,"outputTokens":100,"totalTokens":900}}}]}}"#)
                }
                lines.append(#"{"type":"turn/end","time":\#(boundary+240),"data":{"turn":1,"reason":{"kind":"completed"}}}"#)
                try! Data(lines.joined(separator:"\n").utf8).write(to:log)
                return DatabaseTurns.harnessHistory(log)
            }
            let single=history(second:false),both=history(second:true)
            let settled=Date(timeIntervalSince1970:Double(boundary-2))
            precondition(single.turns.first?.tokens==900 && single.usage.first?.date==settled)
            precondition(single.turns.first?.outputs.isEmpty==true)
            precondition(single.turns.first?.at.timeIntervalSince1970==Double(boundary+240))
            precondition(both.turns.first?.tokens==1800 && Set(both.usage.map(\.id)).count==2)
            let reply=ProviderEvent(id:ProviderEvent.deepID("relay"),date:settled,total:900,input:800,output:100,hit:600,miss:200)
            var ledger=DeepLedger()
            precondition(ledger.insert(reply) && !ledger.insert(reply))
            let daily=ProviderEvent(id:"statement:d:sample",date:Calendar.current.startOfDay(for:settled),
                                    total:900,input:800,output:100,hit:600,miss:200)
            for cloud in [[:],ProviderEvent.buckets([daily])] {
                for sample in [single,both] {
                    let merged=ProviderHub.combine(harness:ProviderEvent.buckets(sample.usage),requests:ledger.hours,
                                                   statement:[:],cloud:cloud,external:[:])
                    let count=sample.usage.count
                    let total=merged.values.reduce(ProviderBucket(),+)
                    precondition(total.tokens==count*900 && total.cache.hit==count*600 && total.cache.miss==count*200)
                    precondition(merged[boundary-3600]?.tokens==900 && merged.count==count)
                }
            }
        }
    }

    static func checkForks(_ home:URL) {
        let now=Date(timeIntervalSince1970:1770000010)
        let root=home.appendingPathComponent(".dsh/sessions/project")
        let header = #"{"type":"session","version":4,"delegationDepth":0,"isSeeded":true,"parentSession":"root"}"#
        let legacy = #"{"type":"session","version":1,"delegationDepth":0,"seedLength":3}"#
        func row(_ type:String,_ seq:Int,_ payload:String)->String {
            #"{"type":"\#(type)","seq":\#(seq),"time":1770000000000,"data":\#(payload)}"#
        }
        func turn(_ n:Int,_ seq:Int,_ input:Int)->[String] {
            [row("turn/start",seq,#"{"turn":\#(n)}"#),
             row("assistant/message",seq+1,#"{"turn":\#(n),"step":1,"usage":{"inputTokens":\#(input),"cacheReadTokens":6,"outputTokens":2}}"#),
             row("turn/end",seq+2,#"{"turn":\#(n),"reason":{"kind":"completed"}}"#)]
        }
        func save(_ lines:[String],_ file:String="child/session.v4.jsonl")->DatabaseTurns.HarnessHistory {
            let url=root.appendingPathComponent(file)
            try! fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try! Data(lines.joined(separator:"\n").utf8).write(to:url,options:.atomic)
            return DatabaseTurns.harnessHistory(url,now:now)
        }
        let parent=turn(1,0,92),own=turn(2,3,12)
        let marker=row("session/end-seed",3,#"{"inherited":true}"#)
        let inherited=[header]+parent
        let nested=inherited+[marker]+turn(2,4,42)
        let fork=nested+[row("session/end-seed",7,#"{"inherited":true}"#)]+turn(3,8,2)
        precondition(save(inherited+own).usage.isEmpty)
        precondition(save(inherited+[row("session/end-seed",3,"{}")]+turn(2,4,12)).usage.isEmpty)
        precondition(save(inherited+[row("session/end-seed",3,#"{"inherited":1}"#)]+turn(2,4,12)).usage.isEmpty)
        precondition(save(inherited+[marker]+turn(2,5,12)).usage.isEmpty)
        let fresh=header.replacingOccurrences(of:"\"version\":4",with:"\"version\":4,\"createdAt\":1770000001000")
        precondition(save([fresh]+nested.dropFirst()).usage.isEmpty)
        precondition(save([legacy]+parent+own).usage.map(\.total)==[20])
        precondition(save([legacy]+parent+own).turns.isEmpty)
        precondition(save([header.replacingOccurrences(of:"Depth\":0",with:"Depth\":1")]+fork.dropFirst()).usage.isEmpty)
        let child=save(fork+[row("session/end-seed",11,"{}")])
        precondition(child.turns.isEmpty && child.usage.map(\.total)==[10] && child.usage.first?.hit==6)
        let standalone = #"{"type":"session","version":4,"delegationDepth":0,"isSeeded":false}"#
        _=save([standalone]+parent,"root/session.v4.jsonl")
        _=save(fork,"child/session.jsonl")
        let index=LocalUsageIndex(root:home)
        precondition(index.read(.deepseek).map(\.total).sorted()==[10,100])
        precondition(index.deepSeekHistory().map(\.tokens)==[100])
    }

    static func run() {
        let home=URL(fileURLWithPath:fm.currentDirectoryPath)
            .appendingPathComponent("build/.turn-databases-"+UUID().uuidString)
        try! fm.createDirectory(at:home,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:home)}
        checkForks(home)
        let now=Date(),ms=Int(now.timeIntervalSince1970*1000)
        let since=now.addingTimeInterval(-15)
        func read(_ provider:ProviderID,_ file:URL)->[ProviderTurn] {
            DatabaseTurns.read(provider,file:file,since:since,now:now)
        }
        let log=home.appendingPathComponent("session.v4.jsonl")
        let header = #"{"type":"session","delegationDepth":0,"isSeeded":false}"#
        let start = #"{"type":"turn/start","time":\#(ms-14000),"data":{"turn":42}}"#
        let prompt = #"{"type":"approval/asked","time":\#(ms-13000),"data":{"id":"a","toolName":"bash"}}"#
        let ask = #"{"type":"tool/call","time":\#(ms-12000),"data":{"name":"ask_user_question","callId":"q"}}"#
        let answer = #"{"type":"tool/result","time":\#(ms-11000),"data":{"message":{"toolCallId":"q"}}}"#
        let decision = #"{"type":"approval/decided","time":\#(ms-10000),"data":{"id":"a","outcome":"allowed-once"}}"#
        let usage = #"{"type":"assistant/message","seq":8,"time":\#(ms-9000),"data":{"turn":42,"step":1,"usage":{"inputTokens":17,"outputTokens":8,"cacheReadTokens":75,"cacheWriteTokens":0}}}"#
        let packed = #"{"type":"assistant/attempt","seq":9,"time":\#(ms-8000),"data":{"turn":42,"step":2,"stream":[{"type":"chunk","chunk":{"type":"usage","usage":{"inputTokens":1,"outputTokens":0,"totalTokens":1}}},{"type":"chunk","chunk":{"type":"usage","usage":{"inputTokens":3,"outputTokens":17,"totalTokens":20}}}]}}"#
        let end = #"{"type":"turn/end","time":\#(ms),"data":{"turn":42,"reason":{"kind":"completed"}}}"#
        func snapshot(_ lines:[String])->[ProviderTurn] {
            let bytes=Data(lines.joined(separator:"\n").utf8)
            try! bytes.write(to:log)
            return read(.deepseek,log)
        }
        let declared=[header,start]
        precondition(snapshot(declared).first?.state == .running)
        precondition(snapshot(declared+[prompt]).first?.state == .permission)
        let q=snapshot(declared+[prompt,ask]).first
        precondition(q?.state == .question && q?.requestID=="q")
        precondition(snapshot(declared+[prompt,ask,answer]).first?.state == .permission)
        precondition(snapshot(declared+[prompt,ask,answer,decision]).first?.state == .running)
        let partial=snapshot(declared+[usage,packed]).first
        precondition(partial?.state == .running && partial?.tokens==120)
        let done=snapshot(declared+[usage,usage,packed,end,end])
        precondition(done.count==1 && done[0].state == .done && done[0].tokens==120 && done[0].id==q?.id)
        let other=usage.replacingOccurrences(of:#""step":1"#,with:#""step":1,"message":{"source":{"provider":"openai","model":"gpt-5"}}"#)
        let mixed=snapshot(declared+[other,other,packed,end,end])
        precondition(done[0].outputs.map(\.count)==[8,17] && partial?.outputs==done[0].outputs)
        // The task total is unchanged. The separate live DeepSeek channel
        // excludes the OpenAI step without changing the recorded turn.
        var localOnly=done
        localOnly[0].outputs.removeFirst()
        precondition(mixed==localOnly && mixed.first?.outputs.map(\.count)==[17])
        let parts=DatabaseTurns.harnessHistory(log,now:now).usage
        precondition(parts.count==2 && parts[0].id != parts[1].id)
        let external=parts.first{$0.model=="external"}
        precondition(external?.total==100 && external?.input==92 && external?.output==8 && external?.hit==75 && external?.miss==17)
        precondition(parts.first{$0.model==nil}?.total==20)
        // A later sequence can revise the same step, including its route.
        // A retry is a separate billable call even when the step is unchanged.
        let revision = #"{"type":"assistant/attempt","seq":9,"time":\#(ms-8000),"data":{"turn":42,"step":1,"usage":{"inputTokens":10,"outputTokens":20,"cacheReadTokens":40,"cacheWriteTokens":0}}}"#
        let retry = #"{"type":"llm/retry-started","seq":10,"time":\#(ms-7000),"data":{"turn":42,"step":1}}"#
        let final = #"{"type":"assistant/message","seq":11,"time":\#(ms-6000),"data":{"turn":42,"step":1,"usage":{"inputTokens":20,"outputTokens":30,"cacheReadTokens":60,"cacheWriteTokens":0}}}"#
        let revised=declared+[other,revision]
        precondition(snapshot(revised).first?.tokens==70)
        precondition(snapshot(revised+[final,end]).first?.tokens==110)
        precondition(snapshot(revised+[retry,final,end]).first?.tokens==180)
        let billed=DatabaseTurns.harnessHistory(log,now:now).usage
        let charged=ProviderEvent.buckets(billed).values.reduce(ProviderBucket(),+)
        precondition(billed.allSatisfy{$0.model==nil} && charged.tokens==180 && charged.output==50)
        precondition(charged.cache.hit==100 && charged.cache.miss==30)
        let empty = #"{"type":"assistant/message","seq":10,"time":\#(ms-7000),"data":{"turn":42,"step":1}}"#
        let finishedAttempt = #"{"type":"assistant/attempt","seq":10,"time":\#(ms-7000),"data":{"turn":42,"step":1,"stream":[{"type":"chunk","chunk":{"type":"usage","usage":{"inputTokens":7,"outputTokens":3}}},{"type":"chunk","chunk":{"type":"finish"}}]}}"#
        precondition(snapshot(revised+[empty,end]).first?.tokens==70)
        precondition(snapshot(declared+[empty,final,end]).first?.tokens==110)
        precondition(snapshot(revised+[finishedAttempt,final,end]).first?.tokens==120)
        let noSample=empty.replacingOccurrences(of:#""seq":10"#,with:#""seq":11"#)
        precondition(snapshot(revised+[retry,noSample,end]).first?.tokens==nil)
        for ambiguous in [other.replacingOccurrences(of:"gpt-5",with:"deepseek-flash"),
                          other.replacingOccurrences(of:"openai",with:"proxy"),usage] {
            _=snapshot(declared+[ambiguous,packed,end])
            let rows=DatabaseTurns.harnessHistory(log,now:now).usage
            precondition(rows.allSatisfy{$0.model==nil} && rows.reduce(0){$0+$1.total}==120)
        }
        checkSettlementHours(log,header:header)
        precondition(snapshot([header,end]).first?.state == .done)
        let legacy = #"{"type":"session","version":1,"delegationDepth":0,"seedLength":0}"#
        precondition(snapshot([legacy,end]).first?.state == .done)
        precondition(snapshot([legacy.replacingOccurrences(of:"Length\":0",with:"Length\":1"),end]).isEmpty)
        precondition(snapshot([header.replacingOccurrences(of:"false",with:"true"),end]).isEmpty)
        precondition(snapshot([header.replacingOccurrences(of:"0",with:"1"),end]).isEmpty)
        precondition(snapshot(declared+[usage.replacingOccurrences(of:":17,",with:":-1,"),packed,end]).first?.tokens==nil)
        precondition(snapshot(declared+[end.replacingOccurrences(of:"completed",with:"aborted")]).first?.state == .cancelled)
        precondition(snapshot(declared+[end.replacingOccurrences(of:"completed",with:"error")]).first?.state == .failed)
        precondition(snapshot([header,end.replacingOccurrences(of:"\(ms)",with:"\(ms-18000)")]).isEmpty)
        let copy=home.appendingPathComponent("session.jsonl")
        try! fm.createSymbolicLink(at:copy,withDestinationURL:log)
        precondition(read(.deepseek,copy).isEmpty)

        // Four synthetic checksummed Zstandard frames produced with Node
        // zstdCompressSync. Test an initial batch, incremental append, a
        // torn write and recovery without requiring Node on the target Mac.
        let frames=[
            "KLUv/SQ4wQEAeyJ0eXBlIjoic2Vzc2lvbiIsImRlbGVnYXRpb25EZXB0aCI6MCwiaXNTZWVkZWQiOmZhbHNlfQqokroS",
            "KLUv/SQ+8QEAeyJ0eXBlIjoidHVybi9zdGFydCIsInRpbWUiOjE3OTg3NjE2MDAwMDAsImRhdGEiOnsidHVybiI6NDJ9fQoC+7V6",
            "KLUv/SRCEQIAeyJ0eXBlIjoiYXBwcm92YWwvYXNrZWQiLCJ0aW1lIjoxNzk4NzYxNjAxMDAwLCJkYXRhIjp7ImlkIjoiOTkifX0KwPEV0A==",
            "KLUv/SRanQIAEgUSGHBJ3FQfwmxKNeGG6f+HJWBQazKX9MN6L8V777q9BqYW4XnlVOB1QNs+SiDv8qiRfiBiQUPMEQwOya9K/XHlBXBD9PPLEn0XAgA3I8G6FBQACrsj"
        ].map{Data(base64Encoded:$0)!}
        let compressed=home.appendingPathComponent("session.v4.jsonl.zstd")
        let when=Date(timeIntervalSince1970:1798761603)
        func decoded()->[ProviderTurn] {
            DatabaseTurns.read(.deepseek,file:compressed,since:when.addingTimeInterval(-5),now:when)
        }
        try! (frames[0]+frames[1]).write(to:compressed)
        precondition(decoded().first?.state == .running)
        let writer=try! FileHandle(forWritingTo:compressed)
        _=try! writer.seekToEnd()
        try! writer.write(contentsOf:frames[2])
        precondition(decoded().first?.state == .permission)
        try! writer.write(contentsOf:frames[3].dropLast())
        precondition(decoded().isEmpty)
        try! writer.write(contentsOf:frames[3].suffix(1))
        try! writer.close()
        let finished=decoded()
        precondition(finished.first?.state == .done && finished.first?.start != nil && finished==decoded())
        var damaged=frames.reduce(Data(),+)
        damaged[damaged.count-1]^=1
        try! damaged.write(to:compressed,options:.atomic)
        precondition(decoded().isEmpty)
        try! Data(repeating:1,count:1200000).write(to:compressed,options:.atomic)
        precondition(decoded().isEmpty)
        let db=home.appendingPathComponent("session-index.sqlite")
        let runtime=home.appendingPathComponent("runtime-state.sqlite")
        let meter=home.appendingPathComponent("usage-state.sqlite")
        let z=home.appendingPathComponent(".zcode/cli/db/db.sqlite")
        try! fm.createDirectory(at:z.deletingLastPathComponent(),withIntermediateDirectories:true)
        func sql(_ file:URL,_ script:String) {
            var handle:OpaquePointer?
            precondition(sqlite3_open(file.path,&handle)==SQLITE_OK)
            defer {sqlite3_close(handle)}
            precondition(sqlite3_exec(handle,script,nil,nil,nil)==SQLITE_OK)
        }
        sql(db,"""
        CREATE TABLE local_runtime_sessions(session_id,session_kind,parent_session_id,visibility,updated_at_ms);
        INSERT INTO local_runtime_sessions VALUES('a','conversation',NULL,'visible',\(ms)),('b','task','a','visible',\(ms));
        CREATE TABLE local_runtime_turn_ingress(session_id,turn_id,source,status,accepted_at_ms,completed_at_ms);
        INSERT INTO local_runtime_turn_ingress VALUES
          ('a','done','turn','completed',\(ms-10000),\(ms-6000)),('b','sub','turn','completed',\(ms-9000),\(ms)),
          ('a','aborted','turn','aborted',\(ms-5000),\(ms-4000)),('a','ab','turn','failed',\(ms-3900),\(ms-3000)),
          ('a','summary','compaction','completed',\(ms-14000),\(ms)),
          ('a','active','turn','accepted',\(ms-2600),NULL);
        """)
        sql(meter,"""
        CREATE TABLE local_runtime_token_usage(session_id,turn_id,ts,input_tokens,output_tokens,cache_read_tokens,cache_write_tokens);
        INSERT INTO local_runtime_token_usage VALUES ('a','done',\(ms-7500),20,20,4,0),
         ('a','done',\(ms-6200),1,3,1,1),('b','done',\(ms-6200),500,20,0,0);
        """)
        let turns=read(.minimax,db)
        precondition(turns.map(\.state)==[.done,.cancelled,.failed,.running] && turns[0].tokens==50)
        precondition(turns[0].outputs.map(\.count)==[3,20] && turns[0].outputs[0].at<turns[0].at)
        sql(runtime,"""
        CREATE TABLE questionnaire_requests(session_id,request_id,status,created_at,answered_at,dismissed_at,injected_at,response_mode);
        INSERT INTO questionnaire_requests VALUES ('a','q1','pending',\(ms-2400),NULL,NULL,NULL,'async'),
            ('a','q2','pending',\(ms-2200),NULL,NULL,NULL,'sync');
        """)
        let waiting=read(.minimax,db).last
        precondition(waiting?.state == .question && waiting?.requestID=="q2")
        sql(runtime,"UPDATE questionnaire_requests SET status='answered',answered_at=\(ms-1000) WHERE request_id='q2'")
        let resumed=read(.minimax,db).last
        precondition(resumed?.state == .running && resumed?.id==waiting?.id && resumed!.at>waiting!.at)
        sql(z,"""
        CREATE TABLE session(id,parent_id,task_type,time_deleted);
        INSERT INTO session VALUES('one',NULL,'interactive',NULL),('child','one','interactive',NULL),('cron',NULL,'scheduled',NULL);
        CREATE TABLE turn_usage(session_id,turn_id,status,started_at,completed_at,computed_total_tokens,cancelled_by_user);
        INSERT INTO turn_usage VALUES
          ('one','abc','completed',\(ms-23000),\(ms-14000),930,0),
          ('one','def','error',\(ms-8500),\(ms-7000),19,0),
          ('one','ghi','cancelled',\(ms-6300),\(ms-6000),0,1),
          ('one','jkl','running',\(ms-5600),NULL,18,0),
          ('child','hidden','completed',\(ms-3500),\(ms-3000),50,0),
          ('cron','ignored','completed',\(ms-2100),\(ms-2000),20,0);
        """)
        let glm=read(.glm,z)
        precondition(glm.map(\.state)==[.done,.failed,.cancelled,.running] && glm[0].tokens==930 && glm[2].tokens==nil)
        precondition(glm.allSatisfy{$0.outputs.isEmpty})
        let reader=ProviderTurnReader(home:home,enabled:[.glm],since:since)
        var changes=[ProviderTurn]()
        reader.emit={changes.append($0)}
        reader.process([z.path],now:now)
        precondition(changes==glm)
        changes.removeAll()
        sql(z,"""
        CREATE TABLE model_usage(id,session_id,turn_id,completed_at,output_tokens);
        INSERT INTO model_usage VALUES ('model','one','jkl',\(ms-1000),6),
          ('wrong','child','jkl',\(ms-999),80),('wait','one','jkl',NULL,50),
          ('after','one','abc',\(ms-100),900);
        """)
        let detail=read(.glm,z)
        precondition(detail.flatMap(\.outputs).map(\.count)==[6] && detail.map(\.tokens)==glm.map(\.tokens))
        reader.process([z.path+"-wal"],now:now)
        reader.process([z.path],now:now)
        precondition(changes.count==1 && changes[0]==detail.last)
        precondition(DatabaseTurns.read(.glm,file:z,since:now,now:now).isEmpty)
        print("PASS MiniMax turn/query/usage databases, ZCode root turn states, DeepSeek Harness JSONL/Zstd turns, waits, retries and dedup")
    }
}
