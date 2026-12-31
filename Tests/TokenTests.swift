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
        // A profile can include the same events as the local index, plus
        // sessions from other machines. The two sources must never be added.
        var zoned=Calendar(identifier:.gregorian)
        zoned.timeZone=TimeZone(identifier:"America/Los_Angeles")!
        let ref=zoned.date(from:DateComponents(year:2026,month:3,day:9,hour:12))!
        let localHour=Int(ref.timeIntervalSince1970)
        var profile=TokenBook(hours:[.openAI:[localHour:7],.claude:[localHour:2]],turns:["T":7])
        let daily:[JSON]=[["startDate":"2024-02-29","tokens":100],["startDate":"2026-03-02","tokens":30],
                          ["startDate":"2026-03-08","tokens":10],["startDate":"2026-03-09","tokens":8]]
        let raw:JSON=["summary":["lifetimeTokens":148],"dailyUsageBuckets":daily+[daily[0]]]
        profile.account=AccountTokens(raw,calendar:zoned)
        func series(_ span:TokenSpan)->TokenSeries {profile.series(span,agent:.openAI,now:ref,calendar:zoned)}
        check(series(.all).count(.openAI)==148 && series(.all).count(nil)==150 && series(.all).values.reduce(0,+)==148,
              "profile replaces local Codex only, deduplicating repeated dates")
        check(series(.week).values==[0,0,0,0,0,10,8] && series(.month).count(.openAI)==48 && series(.year).count(.openAI)==48,
              "calendar labels survive DST and rolling range boundaries")
        check(series(.today).count(nil)==9 && profile.turns["T"]==7,"today and per-task counts stay local")
        profile.account=AccountTokens(["summary":["lifetimeTokens":172],"dailyUsageBuckets":daily],calendar:zoned)
        check(series(.all).count(.openAI)==172 && profile.account?.partial==true,"lifetime authoritative with partial chart")
        profile.account=AccountTokens(["dailyUsageBuckets":Array(daily.dropLast())],calendar:zoned)
        check(series(.week).shown==6 && series(.today).count(.openAI)==7,"stop the chart before an unreported day")
        check(profile.series(.week,now:ref,calendar:zoned).shown==7,"other agents can have newer records")
        profile.account=AccountTokens(["summary":["lifetimeTokens":0]])
        check(series(.all).count(.openAI)==0 && series(.all).shown==0 && series(.week).count(.openAI)==7,"real zero and local fallback for missing buckets")
        profile.account=AccountTokens(["dailyUsageBuckets":daily],calendar:zoned)
        check(series(.all).count(.openAI)==148,"daily records without lifetime summary")
        profile.account=AccountTokens(["summary":["lifetimeTokens":true],"dailyUsageBuckets":[
            ["startDate":"2026-02-29","tokens":12],["startDate":"2026-03-08","tokens":-1]]])
        check(profile.account==nil && series(.all).count(.openAI)==7,"invalid profile does not hide local records")
        check(b.series(.today,now:Date()).count(.gemini)==nil,"old CLI history is not proof of zero usage today")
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
