import Foundation

func nativeFactsTests(_ check:(Bool,String)->Void) {
    let dir=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/.native-\(UUID().uuidString)")
    defer {try? fm.removeItem(at:dir)}
    do {
        let start=Int(Date().timeIntervalSince1970)-3600
        let stamp=ISO8601DateFormatter()
        func at(_ seconds:Int)->String {stamp.string(from:Date(timeIntervalSince1970:Double(start+seconds)))}
        @discardableResult func write(_ path:String,_ items:[JSON])throws->URL {
            let url=dir.appendingPathComponent(path)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            var data=Data()
            for item in items {data.append(try JSONSerialization.data(withJSONObject:item));data.append(10)}
            try data.write(to:url)
            return url
        }
        let usage:JSON=["input_tokens":60,"cached_input_tokens":40,"output_tokens":5]
        func count(_ seconds:Int,_ total:Int)->JSON {
            ["timestamp":at(seconds),"type":"event_msg","payload":["type":"token_count","info":[
                "total_token_usage":["total_tokens":total],"last_token_usage":usage]]]
        }
        let rollout:[JSON]=[
            ["type":"session_meta","payload":["cwd":"/work/a"]],
            ["timestamp":at(0),"type":"event_msg","payload":["type":"task_started","turn_id":"A"]],
            ["type":"turn_context","payload":["model":"gpt-4.1"]],
            count(3,10_065),count(4,10_065),
            ["type":"turn_context","payload":["cwd":"/work/b","model":"test-model"]],
            count(5,10_130)]
        let file=try write(".codex/sessions/rollout-one.jsonl",rollout)
        try write(".codex/archived_sessions/rollout-one.jsonl",rollout)
        func assistant(_ n:Int)->JSON {
            ["timestamp":at(n),"type":"assistant","message":["id":"same","model":"claude-sonnet-4-6",
                "usage":["input_tokens":10,"output_tokens":n,"cache_read_input_tokens":8,"cache_creation_input_tokens":2]]]
        }
        let code:[JSON]=[
            ["timestamp":at(0),"type":"user","cwd":"/work/a","message":["content":"Test"]],
            assistant(1),assistant(6)]
        try write(".claude/projects/demo/lane.jsonl",code)
        try write(".claude/transcripts/other.jsonl",code)
        try write(".claude/projects/no-proof/missing.jsonl",[
            ["timestamp":at(4),"type":"assistant","message":["id":"other","content":["cwd":"/private/fake"],
                "model":"deepseek-chat","usage":["input_tokens":8,"output_tokens":2]]]])
        func step(_ n:Int)->JSON {
            ["step_index":1,"type":"PLANNER_RESPONSE","source":"MODEL","created_at":at(4),
             "model":"claude-sonnet-4-6","input_tokens":n,"cache_read_tokens":5,"output_tokens":3]
        }
        try write(".gemini/antigravity-ide/brain/\(UUID().uuidString)/.system_generated/logs/transcript.jsonl",[
            ["step_index":0,"type":"USER_INPUT","created_at":at(0),"workspace":["uri":"file:///work/b"]],
            step(2),step(12)])
        let reply:JSON=["timestamp":at(8),"id":"msg","type":"gemini","model":"gemini-test",
                        "tokens":["input":5,"cached":3,"output":2,"total":10]]
        try write(".gemini/tmp/demo/chats/session-a.json",[
            ["workspacePath":"/work/c","messages":[["type":"user","timestamp":at(0)],reply,reply],
             "stats":["total":500]]])
        try write(".gemini/tmp/demo/chats/session-b.jsonl",[
            ["cwd":"/work/d","timestamp":at(9),"stats":["models":["test-model":["tokens":["prompt":10,"output":4]]]]]])
        let index=TokenIndex(root:dir,cache:nil)
        check(index.nativeFactReader()({false}).isEmpty,"Project reader never discovers sessions independently")
        let book=index.read(),reader=index.nativeFactReader()
        let rows=reader({false})
        check(rows.count==7 && rows.reduce(0){$0+$1.tokens}==book.series(.all).count(nil),
              "Native project rows reconcile with all four local ledgers and mirrored logs")
        let codex=rows.filter{$0.service == .native(.openAI)}
        check(codex.count==2 && codex[0].path=="/work/a" && codex[1].path=="/work/b" &&
              codex[0].tokens==65 && codex[0].cache?.hit==40 && codex[0].interval?.duration==3 &&
              codex[1].input==60 && codex[1].output==5 && codex[1].model=="test-model" && codex[1].interval==nil,
              "Codex switches workspace, ignores inherited counters and counts cache once")

        func cumulative(_ n:Int,_ last:JSON?)->JSON {
            var info:JSON=["total_token_usage":["input_tokens":60*n,"cached_input_tokens":40*n,"output_tokens":5*n]]
            info["last_token_usage"]=last
            return ["timestamp":at(n),"type":"event_msg","payload":["type":"token_count","info":info]]
        }
        try write("proof/.codex/sessions/rollout-proof.jsonl",[
            ["type":"session_meta","payload":["cwd":"/work/base","model":"gpt-5.5"]],
            ["type":"turn_context","payload":["turn_id":"A","cwd":"/work/temporary","model":"gpt-5.4"]],
            ["timestamp":at(0),"type":"event_msg","payload":["type":"task_started","turn_id":"A","root_turn_id":"root"]],
            cumulative(1,usage),
            ["type":"turn_context","payload":["turn_id":"B","model":"gpt-5-codex"]],
            cumulative(2,usage),
            ["type":"event_msg","payload":["type":"task_complete","turn_id":"A"]],
            ["timestamp":at(2),"type":"event_msg","payload":["type":"task_started","turn_id":"B"]],
            cumulative(3,usage),
            ["timestamp":at(3),"type":"event_msg","payload":["type":"task_started","turn_id":"C"]],
            cumulative(4,nil),cumulative(6,usage),
            cumulative(7,["input_tokens":59,"cached_input_tokens":40,"output_tokens":6]),
            cumulative(8,["input_tokens":60,"cached_input_tokens":39,"output_tokens":5]),
            ["type":"turn_context","timestamp":at(8),"payload":["turn_id":"C","cwd":"/work/next"]],
            cumulative(9,usage)])
        let proof=TokenIndex(root:dir.appendingPathComponent("proof"),cache:nil)
        let counts=proof.read(),calls=proof.nativeFactReader()({false})
        check(calls.count==8 && calls[0].path=="/work/temporary" && calls[0].model=="gpt-5.4" &&
              calls[1].model=="gpt-5.4" && calls[1].interval?.duration==2 &&
              calls[2].path=="/work/base" && calls[2].model=="gpt-5-codex" &&
              calls[3].path=="/work/base" && calls[3].model=="gpt-5.5" && counts.turns["root"]==130 &&
              calls.last?.path=="/work/next" && calls.last?.interval?.duration==1,
              "Codex matches early contexts by child turn ID, restores defaults and times each workspace separately")
        let values=ModelPricing.values(calls)[.native(.openAI)]
        check(values?.tokens==585 && values?.dollars != nil && counts.series(.all).count(.openAI)==585 &&
              calls.count==8 && calls[4].tokens==130 && calls[4].cache?.hit==80 &&
              calls[3...6].allSatisfy{$0.input==nil && $0.output==nil && (ModelPricing.estimate($0) ?? 0)>0},
              "Cumulative-only, multi-call and conflicting Codex readings retain all tokens at the peak rate even without a split")
        let claude=rows.first{$0.model=="claude-sonnet-4-6" && $0.service == .native(.claude)}
        check(claude?.path=="/work/a" && claude?.tokens==26 && claude?.input==20 &&
              claude?.cacheWrite==2 && claude?.cache?.miss==12 && claude?.interval?.duration==6,
              "Claude joins streamed message IDs with measured input and observed duration")
        let unknown=rows.first{$0.model=="deepseek-chat"}
        let deep=index.nativeFactReader(deepAPI:true)({false}).first{$0.service == .provider(.deepseek)}
        check(unknown?.tokens==10 && unknown?.path==nil && unknown?.interval==nil && unknown?.cache==nil &&
              deep?.tokens==10,"Ignore embedded paths and preserve DeepSeek routing for Claude calls")
        let ag=rows.first{$0.service == .native(.antigravity)}
        check(ag?.tokens==20 && ag?.path=="file:///work/b" && ag?.interval?.duration==4 && ag?.cache?.hit==5,
              "Antigravity counts only the last valid model step with workspace metadata")
        let gem=rows.first{$0.service == .native(.gemini) && $0.path=="/work/c"}
        check(gem?.tokens==10 && gem?.interval?.duration==8 && gem?.cache?.hit==3 &&
              rows.contains{$0.path=="/work/d" && $0.model=="test-model" && $0.tokens==14 && $0.interval==nil},
              "Gemini message IDs supersede summaries and isolated model stats have no inferred duration")
        let recent=index.nativeFactReader(since:Date(timeIntervalSince1970:Double(start+8)))({false})
        check(recent.count==2 && recent.allSatisfy{$0.service == .native(.gemini)},
              "Narrow native project queries respect the requested date")
        try write("roots/.codex/sessions/rollout-one.jsonl",[
            ["type":"session_meta","payload":["cwd":"/code/Atlas/app","git":["root":"/code/Atlas"]]],
            ["type":"turn_context","payload":["metadata":["cwd":"/code/Atlas/lib"]]],count(3,65)])
        try write("roots/.claude/projects/demo/lane.jsonl",[
            ["timestamp":at(0),"type":"user","working_directory":"/code/Atlas/tests"],assistant(6)])
        try write("roots/.gemini/tmp/demo/chats/session-one.json",[
            ["workspaceFolders":[["uri":["scheme":"file","path":"/code/Atlas"]]],"messages":[reply]]])
        try write("roots/.gemini/tmp/demo/chats/session-two.json",[
            ["workspaceFolders":[["path":"/code/one"],["path":"/code/two"]],"messages":[reply]]])
        try write("roots/.gemini/antigravity/brain/\(UUID().uuidString)/.system_generated/logs/transcript.jsonl",[
            ["step_index":0,"type":"USER_INPUT","created_at":at(0),
             "workspace":["uri":["scheme":"vscode-remote","path":"/code/Atlas"]]],step(12)])
        let roots=TokenIndex(root:dir.appendingPathComponent("roots"),cache:nil)
        let source=roots.read(),events=roots.nativeFactReader()({false})
        let projects=ProjectRow.group(UsageFact.projects(events))
        check(events.first{$0.service == .native(.openAI)}?.path=="/code/Atlas/lib" &&
              projects.count==2 && projects.first?.path=="/code/Atlas" && projects.first?.tokens==101 &&
              projects.first?.agents.count==3 && projects.last?.path==nil && projects.last?.tokens==30 &&
              projects.reduce(0){$0+$1.tokens}==source.series(.all).count(nil),
              "local repository root joins explicit Codex, Claude and Gemini metadata but rejects a remote or ambiguous workspace")
        func modelOnly(_ n:Int,_ name:String)->JSON {
            ["timestamp":at(n),"type":"event_msg","payload":["type":"token_count","info":[
                "model":name,"last_token_usage":["total_tokens":10],"total_token_usage":["total_tokens":n*10]]]]
        }
        try write("models/.codex/sessions/rollout-one.jsonl",[
            modelOnly(1,"gpt-5.4"),["type":"turn_context","payload":["model":"gpt-5.5"]],
            modelOnly(2,"gpt-5.5"),modelOnly(3,"gpt-5.4"),modelOnly(5,"gpt-5.5")])
        let models=TokenIndex(root:dir.appendingPathComponent("models"),cache:nil)
        let totals=models.read(),reported=models.nativeFactReader()({false})
        check(reported.map(\.model)==["gpt-5.4","gpt-5.5",nil,nil] &&
              reported.allSatisfy{$0.input==nil && $0.output==nil} && totals.series(.all).count(nil)==50,
              "explicit model survives a missing split while conflicting IDs and multi-request deltas remain unknown")
        let stale=index.nativeFactReader()
        try Data("changed\n".utf8).write(to:file)
        check(!stale({false}).contains{$0.service == .native(.openAI)} && reader({true}).isEmpty,
              "Ignore changed snapshots and discard cancelled project scans")
        var fork=code
        fork[0]["cwd"]="/work/conflict"
        try write(".claude/projects/demo/fork.jsonl",fork)
        var unmeasured=step(9)
        unmeasured["cache_read_tokens"]=nil
        try write(".gemini/antigravity/brain/\(UUID().uuidString)/.system_generated/logs/transcript.jsonl",[unmeasured])
        let updated=index.read(),changes=index.nativeFactReader()({false})
        let copies=changes.filter{$0.service == .native(.claude) && $0.model=="claude-sonnet-4-6"}
        check(copies.count==1 && copies.first?.tokens==26 && copies.first?.path==nil,
              "Conflicting Claude workspace copies leave the single charge unassigned")
        let cache=updated.series(.all,agent:.antigravity).cache
        check(cache==CacheSample(hit:5,miss:12) &&
              changes.contains{$0.service == .native(.antigravity) && $0.tokens==12 && $0.cache==nil},
              "Antigravity missing cache telemetry is excluded from the weighted denominator")

        let mirror=dir.appendingPathComponent("mirror")
        try fm.createDirectory(at:mirror,withIntermediateDirectories:true)
        let archive=mirror.appendingPathComponent("archive.plist"),indexCache=mirror.appendingPathComponent("cache.plist")
        let id="A0123456-789A-4BCD-8EF0-123456789ABC"
        let primary="mirror/.gemini/antigravity/brain/\(id)/.system_generated/logs/transcript.jsonl"
        let secondary="mirror/.gemini/antigravity-ide/brain/\(id.lowercased())/.system_generated/logs/transcript_full.jsonl"
        let old=ArchivedSession(agent:Agent.antigravity.rawValue,hours:[start:20],splits:[:],cache:[:],
                                gravitySteps:1,archivedAt:Date())
        try PropertyListEncoder().encode(["ag:"+id:old,"ag:"+id.lowercased():old]).write(to:archive)
        let mirrored=TokenIndex(root:mirror,cache:indexCache,archive:archive)
        check(mirrored.read().gravityTokens==20,"Legacy Antigravity archive UUID aliases resolve to one conversation")
        let primaryURL=try write(primary,[step(12)])
        let secondaryURL=try write(secondary,[step(12)])
        let live=mirrored.read()
        check(live.gravityTokens==20 && live.gravitySteps==1 && live.gravityHistory.first?.job.id=="ag:\(id):-1" &&
              mirrored.nativeFactReader()({false}).count==1,
              "Cross-directory Antigravity mirrors preserve source priority and original task IDs")
        try fm.removeItem(at:primaryURL)
        check(mirrored.read().gravityTokens==20,"Removing the primary mirror does not archive a still-live session")
        try fm.removeItem(at:secondaryURL)
        let archived=mirrored.read()
        let restarted=TokenIndex(root:mirror,cache:indexCache,archive:archive)
        let retained=restarted.read()
        try write(primary,[step(12)])
        check(archived.gravityTokens==20 && retained.gravityTokens==20 && restarted.read().gravityTokens==20,
              "Pruning, reopening and restoring an Antigravity mirror retain its usage exactly once")
    } catch {check(false,"Native facts fixture failed \(error)")}
}
