import Foundation

@main
struct TokenTests {
    static func main() throws {
        func check(_ ok:Bool,_ what:String) {
            guard ok else {print("FAIL",what);exit(1)}
            print("PASS",what)
        }
        let root=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/.tokens-"+UUID().uuidString)
        defer {try? fm.removeItem(at:root)}
        let cache=root.appendingPathComponent("test.plist")
        let file=root.appendingPathComponent(".codex/sessions/2026/12/rollout-one.jsonl")
        let g=root.appendingPathComponent(".gemini/tmp/demo/chats/session-a.json")
        let gc=root.appendingPathComponent(".gemini/tmp/demo/chats/session-b.jsonl")
        let cl=root.appendingPathComponent(".claude/projects/demo/session.jsonl")
        for u in [file,g,cl] {try fm.createDirectory(at:u.deletingLastPathComponent(),withIntermediateDirectories:true)}
        let cal=Calendar.current
        let now=cal.startOfDay(for:Date()).addingTimeInterval(-3600*24*5)
        let midnight=cal.startOfDay(for:now)
        let iso=ISO8601DateFormatter()
        iso.formatOptions.insert(.withFractionalSeconds)
        let t=iso.string(from:midnight), earlier=iso.string(from:midnight.addingTimeInterval(-2))
        func count(_ time:String,_ n:Int,_ last:Int)->String {
            #"{"timestamp":"\#(time)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(n)},"last_token_usage":{"total_tokens":\#(last)}}}}"#+"\n"
        }
        let start = #"{"type":"event_msg","payload":{"type":"task_started","turn_id":"A"}}"#+"\n"
        let child = #"{"type":"event_msg","payload":{"type":"task_started","turn_id":"B","root_turn_id":"A"}}"#+"\n"
        let sample=start+count(earlier,100500,500)+count(t,100500,500)+String(repeating:"x",count:512345)+"\n"+count(t,101500,1000)+child
        let more=count(t,104500,3000)
        try Data((sample+String(more.prefix(27))).utf8).write(to:file)
        let cli = #"{"id":"G","type":"gemini","timestamp":"\#(t)","tokens":{"total":25}}"#
        try Data(("{\"messages\":["+cli+"]}").utf8).write(to:g)
        try Data((cli+"\n"+cli+"\n").utf8).write(to:gc)
        let row = #"{"type":"assistant","timestamp":"\#(t)","message":{"id":"a","usage":{"input_tokens":10,"output_tokens":20,"cache_read_input_tokens":30,"cache_creation_input_tokens":40}}}"#
        try Data((row+"\n"+row+"\n").utf8).write(to:cl)
        let index=TokenIndex(root:root,cache:cache)
        let first=index.read()
        check(first.turns["A"]==1500,"skip inherited totals, duplicates and incomplete lines")
        let second=TokenIndex(root:root,cache:cache)
        check(second.read()==first && second.scanned==0,"warm start without reading session contents")
        check(second.read(full:false)==first && second.scanned==0,"unchanged live tick skips indexing")
        let out=try FileHandle(forWritingTo:file)
        try out.seekToEnd()
        try out.write(contentsOf:Data(more.dropFirst(27).utf8))
        try out.close()
        let b=second.read(full:false)
        check(b.turns["A"]==4500 && second.scanned==1,"append only plus subtask attribution")
        let today=b.series(.today,now:now)
        check(today.count(.openAI)==4000 && today.count(.claude)==100 && today.count(.gemini)==50 && today.count(nil)==4150,"local midnight and all three agent counters")
        check(b.series(.week,now:now).values.count==7 && b.series(.week,now:now).count(nil)==4650,"rolling seven days")
        check((28...31).contains(b.series(.month,now:now).values.count) && (12...13).contains(b.series(.year,now:now).values.count),"calendar month and year")
        check(b.series(.all,agent:.claude,now:now).values.reduce(0,+)==100 && TokenBook().series(.all).count(nil)==nil,"filter plus unknown vs zero")
        try Data((start+count(t,8,8)).utf8).write(to:file)
        check(second.read().turns["A"]==8,"truncated file replaces former buckets")
        try fm.removeItem(at:file)
        check(second.read(full:false).turns["A"]==nil,"removed live file drops stale totals")
        let other=root.appendingPathComponent(".codex/sessions/rollout-next.jsonl")
        try Data((start+count(t,17,17)).utf8).write(to:other)
        check(second.read().turns["A"]==17,"new sessions are discovered on refresh")
        check(million(nil)=="—" && million(14)=="<0.001M" && million(1_234_567)=="1.23M","M precision")
        if CommandLine.arguments.contains("--local") {
            let helper=URL(fileURLWithPath:fm.currentDirectoryPath+"/Sources/Archive.cjs")
            let local=TokenIndex(cache:cache,helper:helper)
            let start=Date()
            let book=local.read()
            print("indexed",local.scanned,"files in",-start.timeIntervalSinceNow,"seconds",book.turns.count,"tasks")
            print("recorded",book.series(.all).count(nil) ?? -1,"today",book.series(.today).count(nil) ?? -1)
            check(book.series(.all).count(.openAI) != nil && !book.incomplete,"real archives and plain files")
            let fresh=TokenIndex(cache:cache,helper:helper)
            let baseline=Date()
            let warm=fresh.read()
            print("warm",-baseline.timeIntervalSinceNow,"seconds, rescans",fresh.scanned)
            check(warm.series(.all).count(nil) ?? 0 >= book.series(.all).count(nil) ?? 0,"live warm load")
        }
    }
}
