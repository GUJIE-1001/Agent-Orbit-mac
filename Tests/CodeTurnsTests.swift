import Foundation

enum CodeTurnsTests {
    static func run() {
        let home=URL(fileURLWithPath:fm.currentDirectoryPath)
            .appendingPathComponent("build/.code-turns-"+UUID().uuidString)
        defer {try? fm.removeItem(at:home)}
        let now=Date(),ms=Int(now.timeIntervalSince1970*1000)-5000
        let kimiPath=".kimi-code/sessions/ws/one/agents/main/wire.jsonl"
        let grokPath=".grok/sessions/project/one/updates.jsonl"
        let qwenPath=".qwen/projects/work/chats/session.jsonl"
        @discardableResult func save(_ path:String,_ lines:[String])->URL {
            let file=home.appendingPathComponent(path)
            try! fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try! Data(lines.joined(separator:"\n").utf8).write(to:file)
            return file
        }
        func read(_ provider:ProviderID,_ path:String,_ lines:[String])->[ProviderTurn] {
            CodeTurns.read(provider,file:save(path,lines),now:now)
        }
        var wire=[
            #"{"type":"turn.prompt","agentId":"main","turnId":0,"time":\#(ms),"trigger":"normal","input":"PRIVATE"}"#,
            #"{"type":"usage.record","agentId":"main","usageScope":"turn","time":\#(ms+1),"messageId":"a","usage":{"inputOther":12,"inputCacheRead":75,"inputCacheCreation":13,"output":6}}"#
        ]
        wire += [wire[1],wire[1].replacingOccurrences(of:"\"turn\"",with:"\"prediction\""),
                 #"{"type":"usage.record","agentId":"main","usageScope":"turn","time":\#(ms+2),"messageId":"b","usage":{"inputOther":14,"output":10}}"#]
        let first=read(.kimi,kimiPath,wire)
        precondition(first.count==1 && first[0].state == .running && first[0].tokens==130)
        precondition(first[0].outputs.map(\.count)==[6,10])
        wire.append(#"{"type":"interaction.request","agentId":"main","id":"a","time":\#(ms+3),"kind":"approval","request":"PRIVATE"}"#)
        wire.append(#"{"type":"interaction.request","agentId":"main","id":"b","time":\#(ms+4),"kind":"question"}"#)
        let request=read(.kimi,kimiPath,wire)[0]
        precondition(request.id==first[0].id && request.state == .permission && request.requestID=="a")
        wire.append(#"{"type":"interaction.resolved","agentId":"main","time":\#(ms+5),"id":"a"}"#)
        precondition(read(.kimi,kimiPath,wire).first?.state == .question)
        wire.append(#"{"type":"interaction.resolved","agentId":"main","time":\#(ms+6),"id":"b"}"#)
        let resumed=read(.kimi,kimiPath,wire)[0]
        precondition(resumed.state == .running && resumed.requestID==nil && resumed.at>request.at)
        let done = #"{"type":"turn.ended","time":\#(ms+7),"turnId":0,"agentId":"main","reason":"completed","continuation":"none"}"#
        wire += [done,done,"{\"type\":\"usage.record\""]
        let end=read(.kimi,kimiPath,wire)
        precondition(end.count==1 && end[0].state == .done && end[0].tokens==130 && end[0].start==first[0].start)
        let delayed = #"{"type":"usage.record","agentId":"main","usageScope":"turn","turnId":0,"time":\#(ms+10),"messageId":"late","usage":{"inputOther":7,"output":2}}"#
        let enriched=read(.kimi,kimiPath,Array(wire.dropLast())+[delayed]).first!
        precondition(enriched.at==end[0].at && enriched.tokens==139)
        precondition(enriched.outputs.map(\.count)==[6,10,2])
        for (reason,state) in [("cancelled",ProviderTurn.State.cancelled),("failed",.failed),("blocked",.failed)] {
            precondition(read(.kimi,kimiPath,[done.replacingOccurrences(of:"completed",with:reason)]).first?.state==state)
        }
        precondition(read(.kimi,kimiPath.replacingOccurrences(of:"main",with:"subagent"),wire).isEmpty)
        precondition(read(.kimi,kimiPath,[wire[1]]).isEmpty)
        precondition(read(.kimi,kimiPath,[done.replacingOccurrences(of:"main",with:"helper")]).isEmpty)
        let intro = #"{"params":{"_meta":{"agentTimestampMs":\#(ms),"promptId":"p"},"update":{"sessionUpdate":"user_message_chunk"}}}"#
        let progress = #"{"params":{"_meta":{"agentTimestampMs":\#(ms+1),"turnStartMs":\#(ms),"promptId":"p"},"update":{"sessionUpdate":"agent_message_chunk"}}}"#
        let terminal = #"{"params":{"_meta":{"agentTimestampMs":\#(ms+2)},"update":{"sessionUpdate":"turn_completed","stop_reason":"end_turn","prompt_id":"p","usage":{"inputTokens":100,"cachedReadTokens":75,"outputTokens":9,"reasoningTokens":7}}}}"#
        let grok=read(.grok,grokPath,[intro,progress,progress])
        precondition(grok.count==1 && grok[0].state == .running && grok[0].tokens==nil)
        let grokEnd=read(.grok,grokPath,[intro,progress,terminal,terminal])
        precondition(grokEnd.count==1 && grokEnd[0].id==grok[0].id && grokEnd[0].state == .done && grokEnd[0].tokens==109)
        precondition(grokEnd[0].outputs.isEmpty)
        precondition(grokEnd[0].detail?.hit==75 && grokEnd[0].detail?.calls==nil)
        save(grokPath.replacingOccurrences(of:"updates.jsonl",with:"signals.json"),[#"{ "contextWindowTokens":500,"contextTokensUsed":415 }"#])
        let compact=#"{"params":{"_meta":{"totalTokens":415},"update":{"sessionUpdate":"auto_compact_completed","tokens_after":0}}}"#
        let context=read(.grok,grokPath,[intro,progress,compact])
        precondition(context.first?.contextUsed==0 && context.first?.contextLimit==500)
        let old=#"{"params":{"_meta":{"agentTimestampMs":\#(ms+2)},"update":{"sessionUpdate":"turn_completed","stop_reason":"end_turn","prompt_id":"p","elapsed_ms":2}}}"#
        let usagePath=grokPath.replacingOccurrences(of:"updates.jsonl",with:"usage.json")
        let sample = #"{"turns":[{"turnNumber":2,"endedAt":\#(ms+2),"inputTokens":7,"outputTokens":3}]}"#
        save(grokPath,[])
        precondition(read(.grok,usagePath,[sample]).isEmpty)
        let fallback=read(.grok,grokPath,[old])
        precondition(fallback.count==1 && fallback[0].tokens==10 && fallback[0].start != nil)
        for (reason,state) in [("cancelled",ProviderTurn.State.cancelled),("error",.failed),("rate_limit",.failed)] {
            precondition(read(.grok,grokPath,[terminal.replacingOccurrences(of:"end_turn",with:reason)]).first?.state==state)
        }
        save(grokPath.replacingOccurrences(of:"updates.jsonl",with:"summary.json"),[#"{ "session_kind":"subagent_resume" }"#])
        precondition(read(.grok,grokPath,[intro,terminal]).isEmpty)
        let user = #"{"type":"user","uuid":"u","promptId":"client","daemonPromptId":"server","timestamp":\#(ms)}"#
        let reply = #"{"type":"assistant","uuid":"m","timestamp":\#(ms+1),"usageMetadata":{"promptTokenCount":50,"totalTokenCount":57,"cachedContentTokenCount":36},"message":{"parts":[{"functionCall":{"id":"ask","name":"ask_user_question"}}]}}"#
        var chat=[user,reply,reply]
        let userTurn=read(.qwen,qwenPath,chat)
        precondition(userTurn.count==1 && userTurn[0].state == .running && userTurn[0].tokens==57)
        precondition(userTurn[0].outputs.map(\.count)==[7])
        let pause = #"{"type":"tool_result","timestamp":\#(ms+2),"toolCallResult":{"status":"awaiting_approval","callId":"ask"}}"#
        chat.append(pause)
        precondition(read(.qwen,qwenPath,chat).first?.state == .question)
        chat.append(pause.replacingOccurrences(of:"awaiting_approval",with:"success"))
        precondition(read(.qwen,qwenPath,chat).first?.state == .running)
        chat.append(#"{"type":"system","timestamp":\#(ms+3),"subtype":"branch_checkpoint","systemPayload":{"v":1,"assistantRecordUuid":"m"}}"#)
        let result = #"{"type":"system","subtype":"turn_result","promptId":"client","systemPayload":{"promptId":"server","state":"completed","startedAt":\#(ms),"endedAt":\#(ms+4)}}"#
        chat += [result,result]
        let checkpoint=read(.qwen,qwenPath,chat)
        precondition(checkpoint.count==1 && checkpoint[0].state == .done && checkpoint[0].id==userTurn[0].id && checkpoint[0].tokens==57)
        chat.append(#"{"type":"system","timestamp":\#(ms+5),"subtype":"turn_attempt","promptId":"client","daemonPromptId":"next"}"#)
        chat.append(result.replacingOccurrences(of:"server",with:"next").replacingOccurrences(of:"completed",with:"cancelled").replacingOccurrences(of:"\(ms+4)",with:"\(ms+6)"))
        let retried=read(.qwen,qwenPath,chat)
        precondition(retried.count==2 && retried[1].state == .cancelled && retried[1].id != userTurn[0].id)
        precondition(read(.qwen,qwenPath,[result.replacingOccurrences(of:"completed",with:"error")]).first?.state == .failed)
        precondition(read(.qwen,qwenPath,[reply]).isEmpty)
        precondition(read(.qwen,qwenPath,[#"{"type":"system","subtype":"parent_session"}"#]+chat).isEmpty)
        let link=home.appendingPathComponent("other/chats/link.jsonl")
        try! fm.createDirectory(at:link.deletingLastPathComponent(),withIntermediateDirectories:true)
        try! fm.createSymbolicLink(at:link,withDestinationURL:save(qwenPath,chat))
        precondition(CodeTurns.read(.qwen,file:link,now:now).isEmpty)

        // Multi-provider context usage verification (Qwen, OpenClaw, Cursor, Copilot)
        let qwenWithModel=[
            #"{"type":"user","uuid":"u2","promptId":"c2","daemonPromptId":"s2","timestamp":\#(ms)}"#,
            #"{"type":"assistant","uuid":"m2","model":"qwen3-coder-plus","timestamp":\#(ms+1),"usageMetadata":{"promptTokenCount":30000,"totalTokenCount":32000}}"#
        ]
        let qwenCtx=read(.qwen,".qwen/projects/ctx/chats/session.jsonl",qwenWithModel)
        precondition(qwenCtx.first?.contextUsed==32000 && qwenCtx.first?.contextLimit==131_072)

        let clawLines=[
            #"{"id":"u1","timestamp":\#(ms),"message":{"role":"user"}}"#,
            #"{"id":"a1","timestamp":\#(ms+2000),"message":{"role":"assistant","model":"claude-sonnet-4-6","stopReason":"end_turn","usage":{"input":10000,"cacheRead":40000,"output":500}}}"#
        ]
        let clawCtx=read(.openclaw,".openclaw/sessions/s1.jsonl",clawLines)
        precondition(clawCtx.first?.contextUsed==50_500 && clawCtx.first?.contextLimit==200_000)

        let cursorLines=[
            #"{"id":"cu1","timestamp":\#(ms),"role":"user"}"#,
            #"{"id":"ca1","timestamp":\#(ms+2000),"role":"assistant","model":"gpt-5.3","status":"completed","usage":{"inputTokens":80000,"outputTokens":1000}}"#
        ]
        let cursorCtx=read(.cursor,".cursor/projects/demo/agent-transcripts/c1.jsonl",cursorLines)
        precondition(cursorCtx.first?.contextUsed==81_000 && cursorCtx.first?.contextLimit==400_000)

        let copilotLines=[
            #"{"id":"p1","type":"user.message","timestamp":\#(ms)}"#,
            #"{"id":"p2","type":"session.usage_info","timestamp":\#(ms+1000),"data":{"currentTokens":42000,"tokenLimit":128000}}"#,
            #"{"id":"p3","type":"assistant.message","timestamp":\#(ms+2000),"data":{"model":"claude-sonnet-4","usage":{"inputTokens":41000,"outputTokens":1000}}}"#
        ]
        let copilotCtx=read(.copilot,".copilot/session-state/sess1/events.jsonl",copilotLines)
        precondition(copilotCtx.first?.contextUsed==42_000 && copilotCtx.first?.contextLimit==200_000)
        let copilotExplicit=read(.copilot,".copilot/session-state/sess2/events.jsonl",Array(copilotLines.prefix(2)))
        precondition(copilotExplicit.first?.contextUsed==42_000 && copilotExplicit.first?.contextLimit==128_000)
        print("PASS Kimi, Grok, Qwen, OpenClaw, Cursor, and Copilot turn snapshots and context usage")
    }
}
