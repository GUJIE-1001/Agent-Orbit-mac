import Foundation

func sessionTests(_ check:(Bool,String)->Void) {
    let root=URL(fileURLWithPath:fm.currentDirectoryPath)
        .appendingPathComponent("build/session-tests-"+UUID().uuidString)
    defer {try? fm.removeItem(at:root)}
    func save(_ path:String,_ lines:[String])->URL {
        let url=root.appendingPathComponent(path)
        try! fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try! Data((lines.joined(separator:"\n")+"\n").utf8).write(to:url)
        return url
    }
    let at=Date(timeIntervalSince1970:1770000000)
    let id=UUID()
    let job=Job(id:"main",agent:.openAI,title:"",start:at,isCodex:true,threadID:id)
    let begin=#"{"type":"event_msg","payload":{"type":"task_started","turn_id":"main"}}"#
    let sample=#"{"type":"event_msg","timestamp":1770000001,"payload":{"type":"token_count","info":{"model_context_window":10000,"total_token_usage":{"total_tokens":88000},"last_token_usage":{"input_tokens":8200,"output_tokens":200,"cached_input_tokens":7100}}}}"#
    let partial=#"{"type":"event_msg","timestamp":1770000002,"payload":{"type":"token_count","info":{"model_context_window":10000,"total_token_usage":{"total_tokens":89000}}}}"#
    let later=#"{"type":"event_msg","timestamp":1770000003,"payload":{"type":"token_count","info":{"model_context_window":10000,"last_token_usage":{"input_tokens":1900,"output_tokens":100,"cached_input_tokens":200}}}}"#
    let file=save(".codex/sessions/rollout-"+id.uuidString.lowercased()+".jsonl",
                  [begin,sample,sample,begin.replacingOccurrences(of:"main",with:"other"),partial,
                   #"{"type":"compacted","payload":{}}"#,later])
    let child=save("child.jsonl",[begin,later])
    let reading=SessionAnalysis.read([(child,2000),(file,8400)],job:job,total:10400,cancelled:{false})
    let points=reading.points
    check(reading.detail?.calls==2 && reading.detail?.input==10100 && points.count==3 &&
          points.first?.fill==84 && points.first?.cache?.hit==7100 && points.first?.high==true &&
          points.map(\.selected)==[true,false,false],
          "Session X-Ray keeps the parent trace separate while combining the selected task totals")
    check(points.count==3 && points[1].fill==nil && points[1].cache==nil &&
          points[2].compacted && points[2].fill==20 && points[2].missSpike(after:points[0]) &&
          !points[2].missSpike(after:points[1]),
          "Cumulative-only updates leave gaps, explicit compaction and measured cache miss spikes remain distinct")
    let cancelled=SessionAnalysis.read([(file,8400)],job:job,total:8400,cancelled:{true})
    check(cancelled.points.isEmpty && cancelled.detail==nil,"Cancelled detail reads discard both session data and summaries")

    let withoutLimit=later.replacingOccurrences(of:#""model_context_window":10000,"#,with:"")
    let early=save("early/rollout-"+id.uuidString.lowercased()+".jsonl",[
        #"{"type":"turn_context","payload":{"turn_id":"main","model":"gpt-5.4"}}"#,
        begin,withoutLimit,
        #"{"type":"turn_context","payload":{"turn_id":"unrelated","model":"gpt-4o"}}"#,
        begin.replacingOccurrences(of:"main",with:"other"),
        withoutLimit.replacingOccurrences(of:"1770000003",with:"1770000004")])
    let earlyPoints=SessionAnalysis.read([(early,2000)],job:job,total:2000,cancelled:{false}).points
    check(earlyPoints.count==2 && earlyPoints[0].fill==0.5 && earlyPoints[0].selected &&
          earlyPoints[1].fill==nil && !earlyPoints[1].selected,
          "Codex context limits follow the matching pre-start model and never carry into an unrelated turn")

    let claude=Job(id:"cc:fixture",agent:.claude,title:"",start:at)
    let stream=#"{"type":"assistant","timestamp":1770000001,"message":{"id":"a","model":"claude-sonnet-4","usage":{"input_tokens":10000,"output_tokens":1000,"cache_read_input_tokens":30000}}}"#
    let transcript=save("claude.jsonl",[
        #"{"type":"user","timestamp":1770000000,"message":{"content":"sample"}}"#,
        stream,stream.replacingOccurrences(of:"\"output_tokens\":1000",with:"\"output_tokens\":2000"),
        #"{"type":"assistant","timestamp":1770000002,"message":{"id":"missing","model":"claude-sonnet-4"}}"#,
        #"{"type":"system","subtype":"compact_boundary"}"#,
        #"{"type":"assistant","timestamp":1770000003,"message":{"id":"b","model":"unknown","usage":{"input_tokens":400,"output_tokens":100}}}"#
    ])
    let cc=SessionAnalysis.read([(transcript,42500)],job:claude,total:42500,cancelled:{false})
    check(cc.points.count==3 && cc.points.first?.fill==21 && cc.points.first?.cache?.rate==75 &&
          cc.points[1].fill==nil && cc.points[1].cache==nil &&
          cc.points.last?.fill==nil && cc.points.last?.cache==nil && cc.points.last?.compacted==true,
          "Claude streaming snapshots merge by message and unknown models keep their gaps")

    let gravity=Job(id:"ag:fixture:2",agent:.antigravity,title:"",start:at)
    let step=#"{"type":"PLANNER_RESPONSE","source":"MODEL","step_index":3,"model":"claude-sonnet-4","created_at":1770000001,"input_tokens":15000,"output_tokens":1000}"#
    let agFile=save("gravity.jsonl",[
        #"{"type":"USER_INPUT","step_index":2,"created_at":1770000000}"#,step,step
    ])
    let ag=SessionAnalysis.read([(agFile,16000)],job:gravity,total:16000,cancelled:{false})
    check(ag.points.count==1 && ag.points.first?.fill==8 && ag.points.first?.cache==nil &&
          ag.detail?.hit==nil && ag.detail?.input==15000,
          "Antigravity counts a rewritten non-Gemini step once and leaves an absent cache meter unknown")

    _=save(".gemini/tmp/demo/chats/session-fixture.json",[
        #"{"messages":[{"type":"user","timestamp":1770000000},{"type":"gemini","id":"a","timestamp":1770000001,"context_window":10000,"tokens":{"input":1700,"output":300,"total":2000}}]}"#
    ])
    let cli=Job(id:"gcli:session-fixture:\(at.timeIntervalSince1970)",agent:.gemini,title:"",start:at)
    let index=TokenIndex(root:root,cache:nil,helper:nil)
    _=index.read()
    let files=index.sessionFiles(for:cli,total:2000)
    let gemini=SessionAnalysis.read(files,job:cli,total:2000,cancelled:{false})
    check(gemini.points.count==1 && gemini.points.first?.fill==20 && gemini.points.first?.cache==nil &&
          gemini.detail?.input==1700 && gemini.detail?.output==300 && gemini.detail?.children==nil,
          "Gemini CLI resolves the indexed session and uses its explicit context limit")
}
