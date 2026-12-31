import Foundation

@main
struct TokenTests {
    static func main() throws {
        func check(_ ok:Bool,_ what:String) {
            guard ok else {print("FAIL",what);exit(1)}
            print("PASS",what)
        }
        try checkClaudeTokens(check)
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
        check(b.codeHistory.count==1 && b.codeHistory.first?.job.isClaudeCode==true &&
              b.tokens(for:b.codeHistory[0].job)==100,"Code log yields one real task including cached tokens")
        let copied=cl.deletingLastPathComponent().appendingPathComponent("fork.jsonl")
        try Data((row+"\n").utf8).write(to:copied)
        let shared=second.read()
        check(shared.codeHistory.count==1 && shared.series(.today,now:now).count(.claude)==100,
              "copied Claude message IDs across local transcripts count once")
        try fm.removeItem(at:copied)
        let stream=try FileHandle(forWritingTo:cl)
        try stream.seekToEnd()
        let revised=row.replacingOccurrences(of:"output_tokens\":20",with:"output_tokens\":21")+"\n"
        try stream.write(contentsOf:Data(revised.prefix(30).utf8))
        check(second.read().series(.today,now:now).count(.claude)==100,"ignore a partial Code record")
        try stream.write(contentsOf:Data(revised.dropFirst(30).utf8))
        try stream.close()
        let beforeUpdate=second.scanned
        let updated=second.read(full:false)
        check(updated.series(.today,now:now).count(.claude)==101 && updated.codeHistory.count==1 && second.scanned==beforeUpdate+1,
              "incremental Code read replaces a streamed message without another task")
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
        let filtered=profile.series(.all,agent:.claude,now:ref,calendar:zoned)
        check(filtered.count(nil)==150 && filtered.values.reduce(0,+)==2,"short agent history keeps the full sidebar total")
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
        check(profile.series(.all,agent:.claude,now:ref,calendar:zoned).count(nil)==150,"agent filter never truncates other daily records")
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
        let brain=root.appendingPathComponent(".gemini/antigravity/brain")
        func logs()->URL {brain.appendingPathComponent(UUID().uuidString+"/.system_generated/logs")}
        let one=logs(),two=logs()
        let main=one.appendingPathComponent("transcript.jsonl")
        let full=one.appendingPathComponent("transcript_full.jsonl")
        let chunk=one.appendingPathComponent("chunks/transcript/000.jsonl")
        try fm.createDirectory(at:chunk.deletingLastPathComponent(),withIntermediateDirectories:true)
        try fm.createDirectory(at:two,withIntermediateDirectories:true)
        func step(_ i:Int,_ input:Int,_ model:String="gemini-test")->String {
            #"{"step_index":\#(i),"source":"MODEL","type":"PLANNER_RESPONSE","created_at":"\#(t)","model":"\#(model)","input_tokens":\#(input),"cache_read_tokens":30,"output_tokens":5}"#+"\n"
        }
        let rows=step(0,1)+step(0,5)+step(1,7)+step(2,30,"claude-test")+step(3,-1)
        for f in [main,full,chunk] {try Data(rows.utf8).write(to:f)}
        try Data(step(0,5).utf8).write(to:two.appendingPathComponent("transcript_full.jsonl"))
        let a=second.read()
        check(a.gravitySteps==3 && a.gravityTokens==122 && a.series(.today,now:now).count(.gemini)==172,
              "Antigravity counts each Gemini conversation/step once, includes cache and preserves CLI")
        let sameDay=a.series(.today,now:now)
        check(a.gravityToday(sameDay)==122 && sameDay.count(.gemini)==172 && b.gravityToday(today)==nil,
              "Antigravity today excludes CLI and unavailable logs stay blank")
        let tomorrow=cal.date(byAdding:.day,value:1,to:now)!
        check(a.gravityToday(a.series(.today,now:tomorrow))==0,"Antigravity today resets at local midnight without re-indexing")
        var cross=a
        cross.chat.hours[Int(midnight.timeIntervalSince1970)]=2_580_000
        cross.gravityHours[Int(cal.dateInterval(of:.hour,for:midnight.addingTimeInterval(-2))!.start.timeIntervalSince1970)]=100
        let combinedDay=cross.series(.today,now:now)
        check(cross.gravityToday(combinedDay)==122 && combinedDay.count(.gemini)==2_580_172 &&
              combinedDay.count(nil)==sameDay.count(nil)!+2_580_000,"overview isolates today without double counting chat, CLI or yesterday")
        for (month,day,length) in [(3,8,23),(11,1,25)] {
            let time=zoned.date(from:DateComponents(year:2026,month:month,day:day,hour:12))!
            let series=a.series(.today,now:time,calendar:zoned)
            cross.gravityHours=Dictionary(uniqueKeysWithValues:series.dates.map{(Int($0.timeIntervalSince1970),1)})
            check(series.dates.count==length && cross.gravityToday(series)==length,"Antigravity day follows daylight saving changes")
        }
        check(a.gravityHistory.count==2 && a.gravityHistory.allSatisfy{$0.job.isGravity} &&
              a.gravityHistory.compactMap{a.tokens(for:$0.job)}.sorted()==[40,82],
              "Antigravity calls share their own task only")
        let handle=try FileHandle(forWritingTo:main)
        try handle.seekToEnd()
        try handle.write(contentsOf:Data((step(1,7)+step(2,6)+step(3,8).dropLast()).utf8))
        try handle.close()
        let appended=second.read(full:false)
        check(appended.gravitySteps==4 && appended.gravityTokens==163 && appended.gravityToday(sameDay)==163,"replayed and unfinished steps do not inflate totals")
        let user = #"{"step_index":1,"type":"USER_INPUT","created_at":"\#(t)"}"#+"\n"
        try Data((step(0,5)+user+step(2,7)+step(2,6)).utf8).write(to:main)
        let split=second.read()
        check(split.gravityHistory.compactMap{split.tokens(for:$0.job)}.sorted()==[40,40,41] &&
              split.gravityTokens==121,"Antigravity splits user turns and replaces edited steps")
        try fm.removeItem(at:main)
        check(second.read().gravityTokens==122,"switch to full transcript without retaining old counts")
        try fm.removeItem(at:one)
        check(second.read().gravityTokens==40,"deleted conversation evicts its buckets")
        let current=cal.startOfDay(for:Date()).addingTimeInterval(9*3600)
        let reset=current.addingTimeInterval(3*86400)
        func reading(_ used:Int,_ offset:Double=0,_ end:Date?=nil,_ plan:String?="Pro")->Quota {
            Quota(primary:WindowLimit(left:1,reset:reset,minutes:300),
                  week:WindowLimit(left:100-used,reset:end ?? reset,minutes:10080),
                  date:current.addingTimeInterval(offset),plan:plan)
        }
        func reply(_ seconds:Double)->ResultEvent {
            let at=current.addingTimeInterval(seconds)
            let j=Job(id:"gem-\(seconds)",agent:.gemini,title:"",start:at)
            return ResultEvent(job:j,end:.done,at:at.addingTimeInterval(2))
        }
        let old=reply(-86400),new=reply(-100),later=reply(30)
        var ledger=GeminiLedger()
        func record(_ q:Quota?,_ jobs:[ResultEvent]=[])->Bool {
            ledger.record(q,finished:jobs)
        }
        var invalid=reading(99)
        invalid.week=nil
        check(!record(nil) && !record(invalid) && !record(reading(90,0,.distantPast)),
              "missing, expired and five-hour readings do not add chat usage")
        let ag=Job(id:"ag:separate",agent:.gemini,title:"",start:new.job.start)
        let separate=ResultEvent(job:ag,end:.done,at:new.at)
        check(record(reading(2),[old,new,new,separate,later]),"first weekly share attributed to matching chats")
        var merged=TokenBook(hours:[.gemini:[Int(cal.dateInterval(of:.hour,for:current)!.start.timeIntervalSince1970):119]],turns:[ag.id:119])
        merged.chat=ledger.totals()
        check(merged.tokens(for:ag)==119 && merged.tokens(for:new.job)==2_580_000 && merged.tokens(for:later.job)==nil,
              "same-time chat and Antigravity tasks keep distinct amounts")
        for span in TokenSpan.allCases {
            let chart=merged.series(span,agent:.gemini,now:current)
            let expected=(span == .today ? 2_580_000:5_160_000)+119
            check(chart.count(.gemini)==expected && chart.count(nil)==expected && chart.values.reduce(0,+)==expected,
                  "combined Gemini total, sidebar and chart agree for \(span)")
        }
        let stored=try PropertyListEncoder().encode(ledger)
        ledger=try PropertyListDecoder().decode(GeminiLedger.self,from:stored)
        check(!record(reading(2,5)) && !record(reading(1,10)) && !record(reading(3,-1)) &&
              !record(reading(4,5,reset.addingTimeInterval(7200))) && ledger.totals()==merged.chat,
              "restart, replay, stale and overlapping weekly readings are idempotent")
        let plans:[(String?,Int)]=[("Google AI Pro",5_160_000),("Ultra 5x",25_820_000),("Ultra 20×",103_280_000),
                                   ("Ultra",0),("Free",0),("Plus",0),("Upgrade to Pro",0),(nil,0)]
        for (plan,amount) in plans {
            var customer=GeminiLedger()
            let changed=customer.record(reading(2,0,nil,plan),finished:[new])
            let total=customer.totals().hours.values.reduce(0,+)
            check(total==amount && changed==(amount>0),"Gemini \(plan ?? "unknown") recognizes only verified weekly rates")
        }
        var migrated=try PropertyListSerialization.propertyList(from:stored,format:nil) as! JSON
        var entries=migrated["changes"] as! [JSON]
        entries[0]["basis"]=nil
        migrated["changes"]=entries
        let legacy=try PropertyListSerialization.data(fromPropertyList:migrated,format:.binary,options:0)
        var prior=try PropertyListDecoder().decode(GeminiLedger.self,from:legacy)
        check(prior.totals().hours.isEmpty && prior.record(reading(2),finished:[]) &&
              prior.totals()==merged.chat,"legacy manual choice replaced by a confirmed matching subscription once")
        var upgraded=ledger
        check(upgraded.record(reading(3,60,nil,"Ultra 5×"),finished:[later]) &&
              upgraded.totals().turns[later.job.start]==12_910_000 && upgraded.totals().turns[old.job.start]==2_580_000,
              "an upgrade never changes earlier task amounts")
        check(record(reading(3,60,reset.addingTimeInterval(-30)),[old,new,later]) &&
              ledger.totals().turns[later.job.start]==2_580_000,
              "minute rounding in a reset does not replay a week")
        let next=reset.addingTimeInterval(7*86400)
        check(record(reading(0,3*86400+1,next)) && ledger.totals().hours.values.reduce(0,+)==7_740_000,
              "weekly reset freezes prior weeks at the selected tier")
        check(record(reading(100,3*86400+180,next,"Ultra 20×")) && ledger.totals().hours.values.reduce(0,+)==5_164_000_000+7_740_000,
              "new week without chat timestamps retains full 64-bit total once")
        var plateau=GeminiLedger()
        check(plateau.record(reading(2),finished:[old,new]) &&
              plateau.record(reading(2,60),finished:[later]) &&
              !plateau.record(reading(2,90),finished:[later]) &&
              plateau.totals().turns[later.job.start]==1_720_000 &&
              plateau.totals().hours.values.reduce(0,+)==5_160_000,
              "a completed reply can share an unchanged percentage without inflating totals")
        var parallel=GeminiLedger()
        let batch=(1...7).map{reply(-Double($0*5))}
        check(parallel.record(reading(1),finished:batch) &&
              parallel.totals().turns.values.reduce(0,+)==2_580_000,
              "seven simultaneous replies share one point without rounding drift")
        if CommandLine.arguments.contains("--local") {
            let helper=URL(fileURLWithPath:fm.currentDirectoryPath+"/Sources/Archive.cjs")
            let local=TokenIndex(cache:cache,helper:helper)
            let start=Date()
            let book=local.read()
            print("indexed",local.scanned,"files in",-start.timeIntervalSinceNow,"seconds",book.turns.count,"tasks")
            print("Antigravity",book.gravitySteps,"steps",book.gravityTokens,"tokens",book.gravityHistory.count,"recent tasks")
            check(book.gravityHistory.allSatisfy{book.tokens(for:$0.job) != nil},"local Antigravity rows have matching token counts")
            print("recorded",book.series(.all).count(nil) ?? -1,"today",book.series(.today).count(nil) ?? -1)
            check(book.series(.all).count(.openAI) != nil && !book.incomplete,"real archives and plain files")
            let fresh=TokenIndex(cache:cache,helper:helper)
            let baseline=Date()
            let warm=fresh.read()
            print("warm",-baseline.timeIntervalSinceNow,"seconds, rescans",fresh.scanned)
            check(warm.gravitySteps==book.gravitySteps && warm.gravityHours==book.gravityHours && warm.gravityHistory==book.gravityHistory,"Antigravity cache round trip")
            check(warm.series(.all).count(nil) ?? 0 >= book.series(.all).count(nil) ?? 0,"live warm load")
        }
    }
}
