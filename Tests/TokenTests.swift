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
        try checkAPIIndex(root.appendingPathComponent("api"),check)
        try checkOutputRate(root.appendingPathComponent("live"),check:check)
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
        try checkNativeDetails(root.appendingPathComponent("formats"),at:midnight,stamp:t,check:check)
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
        try checkHeatmap(zoned,ref,profile,check)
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
        let rows=step(0,1)+step(0,5)+step(1,7)+step(2,30,"")+step(3,-1)
        for f in [main,full,chunk] {try Data(rows.utf8).write(to:f)}
        try Data(step(0,5,"claude-sonnet-4-6").utf8).write(to:two.appendingPathComponent("transcript_full.jsonl"))
        let a=second.read()
        check(a.gravitySteps==3 && a.gravityTokens==122 && a.series(.today,now:now).count(.antigravity)==122 &&
              a.series(.today,now:now).count(.gemini)==50,
              "Antigravity counts both Gemini and non-Gemini models independently from Gemini CLI and rejects empty model")
        let sameDay=a.series(.today,now:now)
        check(a.gravityToday(sameDay)==122 && sameDay.count(.antigravity)==122 && sameDay.count(.gemini)==50 && b.gravityToday(today)==nil,
              "Antigravity today excludes Gemini CLI and unavailable logs stay blank")
        let tomorrow=cal.date(byAdding:.day,value:1,to:now)!
        check(a.gravityToday(a.series(.today,now:tomorrow))==0,"Antigravity today resets at local midnight without re-indexing")
        var cross=a
        cross.chat.hours[Int(midnight.timeIntervalSince1970)]=2_580_000
        cross.gravityHours[Int(cal.dateInterval(of:.hour,for:midnight.addingTimeInterval(-2))!.start.timeIntervalSince1970)]=100
        let combinedDay=cross.series(.today,now:now)
        check(cross.gravityToday(combinedDay)==122 && combinedDay.count(.antigravity)==122 && combinedDay.count(.gemini)==2_580_050 &&
              combinedDay.count(nil)==sameDay.count(nil)!+2_580_000,"overview isolates Antigravity and Gemini without double counting chat, CLI or yesterday")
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
        let ag=Job(id:"ag:separate",agent:.antigravity,title:"",start:new.job.start)
        let separate=ResultEvent(job:ag,end:.done,at:new.at)
        check(record(reading(2),[old,new,new,separate,later]),"first weekly share attributed to matching chats")
        var merged=TokenBook(hours:[.antigravity:[Int(cal.dateInterval(of:.hour,for:current)!.start.timeIntervalSince1970):119]],turns:[ag.id:119])
        merged.chat=ledger.totals()
        check(merged.tokens(for:ag)==119 && merged.tokens(for:new.job)==2_580_000 && merged.tokens(for:later.job)==nil,
              "same-time chat and Antigravity tasks keep distinct amounts")
        for span in TokenSpan.allCases {
            let gemChart=merged.series(span,agent:.gemini,now:current)
            let agChart=merged.series(span,agent:.antigravity,now:current)
            let expectedGem=span == .today ? 2_580_000:5_160_000
            check(gemChart.count(.gemini)==expectedGem && gemChart.values.reduce(0,+)==expectedGem &&
                  agChart.count(.antigravity)==119 && agChart.values.reduce(0,+)==119 &&
                  gemChart.count(nil)==expectedGem+119,
                  "separate Gemini and Antigravity charts and combined total agree for \(span)")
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
        let external = #"{"type":"assistant","timestamp":"\#(t)","message":{"id":"deep-request","model":"deepseek-chat","usage":{"input_tokens":10,"output_tokens":20,"cache_read_input_tokens":90,"cache_creation_input_tokens":0}}}"#
        let via=cl.deletingLastPathComponent().appendingPathComponent("via.jsonl")
        try Data((external+"\n"+external+"\n").utf8).write(to:via)
        let routed=TokenIndex(root:root,cache:nil).read()
        let unsplit=routed.series(.today,now:now)
        let separated=routed.series(.today,now:now,providers:[.deepseek:routed.deepHours],deepAPI:true)
        check(routed.deepCalls.count==1 && routed.deepCalls.first?.id==ProviderEvent.deepID("deep-request")
              && unsplit.count(nil)==separated.count(nil) && unsplit.cache==separated.cache
              && separated.providers[.deepseek]?.cache.rate==90 && separated.providers[.deepseek]?.tokens==120,
              "Claude Code DeepSeek calls switch source without changing totals or cache measurements")
        try checkDeletedSessionRetention(root.appendingPathComponent("retention"),at:midnight,stamp:t,check:check)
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
    private static func checkAPIIndex(_ root:URL,_ check:(Bool,String)->Void) throws {
        let cache=root.appendingPathComponent("test.plist"),archive=root.appendingPathComponent("archive.plist")
        let at=Calendar.current.dateInterval(of:.hour,for:Date())!.start
        let time=Int(at.timeIntervalSince1970)
        func index()->TokenIndex {TokenIndex(root:root,cache:cache,archive:archive)}
        @discardableResult func write(_ relative:String,_ rows:[JSON]) throws -> URL {
            let file=root.appendingPathComponent(relative)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            var data=Data()
            for row in rows {
                data+=try JSONSerialization.data(withJSONObject:row,options:.sortedKeys)
                data.append(10)
            }
            try data.write(to:file)
            return file
        }
        func count(_ total:Int?,_ last:Int?=nil,_ model:String?=nil,at stamp:Int?=nil)->JSON {
            var info=JSON()
            if let total {info["total_token_usage"]=["total_tokens":total]}
            if let last {info["last_token_usage"]=["total_tokens":last]}
            info["model"]=model
            return ["type":"event_msg","timestamp":stamp ?? time,"payload":["type":"token_count","info":info]]
        }
        func context(_ turn:String,_ model:String)->JSON {
            ["type":"turn_context","payload":["turn_id":turn,"model":model,"cwd":"/private/fixture-location"]]
        }
        func start(_ turn:String)->JSON {
            ["type":"event_msg","payload":["type":"task_started","turn_id":turn,"root_turn_id":"parent"]]
        }
        let codex=try write(".codex/sessions/rollout-price.jsonl",[
            context("child-one","openai/gpt-5.4"),start("child-one"),count(100,100),count(100,100),
            context("child-two","gpt-5.5"),count(120),start("child-two"),count(140,20),
            count(nil,10),count(nil,10),count(150,10),count(180,10),count(200,20,"gpt-5.4")])
        try write(".codex/sessions/rollout-old.jsonl",[count(8,8,at:time-2*86400)])
        func code(_ id:String,_ model:String?,_ usage:JSON)->JSON {
            var message:JSON=["id":id,"usage":usage]
            message["model"]=model
            return ["type":"assistant","timestamp":time,"message":message]
        }
        let calls=[code("a","anthropic/claude-sonnet-4-6",["input_tokens":30]),code("a",nil,["output_tokens":20]),
                   code("b","deepseek-v4-pro",["input_tokens":10,"output_tokens":9]),
                   code("c","fixture-unknown-model",["input_tokens":5]),
                   code("d","claude-sonnet-4-6",["input_tokens":2]),code("d","claude-opus-4-6",["output_tokens":3])]
        try write(".claude/projects/demo/main.jsonl",calls)
        try write(".claude/projects/demo/fork.jsonl",calls)
        let direct:JSON=["type":"gemini","id":"message","timestamp":time,"model":"gemini-2.5-flash","tokens":["total":20]]
        let stats:JSON=["timestamp":time,"stats":["models":["gemini-2.5-pro":["total":40]]]]
        try write(".gemini/tmp/demo/chats/session-one.jsonl",[direct,direct,stats])
        try write(".gemini/tmp/demo/chats/session-two.jsonl",[stats,stats])
        var step:JSON=["step_index":1,"type":"PLANNER_RESPONSE","source":"MODEL","created_at":ISO8601DateFormatter().string(from:at),
                       "input_tokens":8,"output_tokens":2,"model":"gemini-2.5-pro"]
        let first=step
        step["model"]="claude-opus-4-6"
        try write(".gemini/antigravity/brain/"+UUID().uuidString+"/.system_generated/logs/transcript.jsonl",[first,step])
        let book=index().read()
        func matches(_ value:APITally?,_ n:Int,_ peakSum:Double)->Bool {
            value?.priced==n && abs((value?.dollars ?? -1)*1e6-peakSum)<0.00001
        }
        check(book.turns["parent"]==200 && matches(book.apiHours[.openAI]?[time],150,120*15+30*30),
              "Codex prices known total-only increments by child turn, excluding repeats, model conflicts and ambiguous jumps")
        check(book.hours[.claude]?[time]==60 && matches(book.apiHours[.claude]?[time],50,50*15) &&
              matches(book.deepHours[time]?.api,19,19*3.96) && book.deepCalls.first?.model=="deepseek-v4-pro",
              "Claude streaming snapshots and forks price once with DeepSeek routed separately")
        check(matches(book.apiHours[.gemini]?[time],60,20*2.5+40*10) &&
              matches(book.apiHours[.antigravity]?[time],10,10*25),
              "Gemini model summaries, direct messages and edited Antigravity steps use the selected records only")
        let saved=try Data(contentsOf:cache)
        check(["openai/gpt-5.4","child-two","fixture-location","fixture-unknown-model","anthropic/claude-sonnet-4-6"]
            .allSatisfy{saved.range(of:Data($0.utf8))==nil},"price cache stores no raw aliases, child context IDs, unknown names or paths")
        var legacy=try PropertyListSerialization.propertyList(from:saved,format:nil) as! [String:JSON]
        for key in Array(legacy.keys) {
            for field in ["apiVersion","apiContext","apiHours"] {legacy[key]?[field]=nil}
            if var old=legacy[key]?["codeCalls"] as? [JSON] {
                for i in old.indices {old[i]["apiModel"]=nil}
                legacy[key]?["codeCalls"]=old
            }
        }
        try PropertyListSerialization.data(fromPropertyList:legacy,format:.binary,options:0).write(to:cache)
        let upgraded=index(),refilled=upgraded.read()
        check(upgraded.scanned==6 && refilled.apiHours==book.apiHours && refilled.hours==book.hours,
              "legacy index backfills today's six active files once without reading yesterday's session")
        let warm=index()
        check(warm.read().apiHours==book.apiHours && warm.scanned==0,"warm pricing restores without rescanning")
        let file=try FileHandle(forWritingTo:codex)
        try file.seekToEnd()
        try file.write(contentsOf:JSONSerialization.data(withJSONObject:count(210,10))+Data([10]))
        try file.close()
        let appended=warm.read(full:false)
        check(warm.scanned==1 && matches(appended.apiHours[.openAI]?[time],160,120*15+40*30),
              "resumed Codex cursor retains its canonical model and prices the new increment once")
        try fm.removeItem(at:codex)
        let retained=warm.read()
        check(retained.apiHours==appended.apiHours && retained.hours==appended.hours,
              "pruned sessions retain API tallies without duplicating live usage")
    }

    private static func checkNativeDetails(_ root:URL,at:Date,stamp:String,check:(Bool,String)->Void) throws {
        func write(_ file:String,_ rows:[JSON])throws {
            let url=root.appendingPathComponent(file)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            var bytes=Data()
            for row in rows {
                bytes+=try JSONSerialization.data(withJSONObject:row,options:.sortedKeys)
                bytes.append(10)
            }
            try bytes.write(to:url)
        }
        func codex(_ total:JSON?,_ last:JSON?,_ seconds:Double)->JSON {
            var info=JSON()
            info["total_token_usage"]=total;info["last_token_usage"]=last
            return ["type":"event_msg","timestamp":at.addingTimeInterval(seconds).timeIntervalSince1970,
                    "payload":["type":"token_count","info":info]]
        }
        func usage(_ input:Int,_ output:Int,_ hit:Int)->JSON {
            ["input_tokens":input,"output_tokens":output,"cache_read_input_tokens":hit,"reasoning_output_tokens":2]
        }
        let last=codex(nil,usage(30,10,20),2)
        let roll=[codex(usage(100,20,60),nil,0),codex(usage(150,30,90),nil,1),last,last,
                  codex(usage(180,40,110),usage(30,10,20),3),codex(["total_tokens":true],nil,4)]
        for path in ["sessions/rollout-abc.jsonl","archived_sessions/rollout-abc.jsonl","sessions/rollout-abc.jsonl.zst"] {
            try write(".codex/"+path,roll)
        }
        let code:JSON=["type":"assistant","timestamp":stamp,"message":["id":"known","usage":
                        ["input_tokens":12,"cache_read_input_tokens":80,"cache_creation":["ephemeral_5m_input_tokens":6,"ephemeral_1h_input_tokens":2],"output_tokens":5]]]
        try write(".claude/transcripts/first.jsonl",[code])
        let desktop="Library/Application Support/Claude/"
        let duplicate:JSON=["type":"assistant","timestamp":stamp,"message":["id":"copy","usage":["input_tokens":2,"output_tokens":3]]]
        try write(desktop+"local-agent-mode-sessions/a/b/.claude/projects/p/retained.jsonl",[code,duplicate])
        try write(desktop+"claude-code-sessions/user/.claude/transcripts/chat.jsonl",[duplicate])
        try write(desktop+"claude-code-sessions/user/workspace/.claude/projects/p/foreign.jsonl",
                  [["type":"assistant","timestamp":stamp,"message":["id":"excluded","usage":["output_tokens":20]]]])
        let direct:JSON=["type":"gemini","timestamp":stamp,"id":"d","tokens":
                         ["promptTokenCount":50,"cachedContentTokenCount":20,"candidatesTokenCount":7,"thoughtsTokenCount":3,"totalTokenCount":60]]
        let old:JSON=["type":"gemini","timestamp":stamp,"id":"o","tokens":
                      ["input":20,"cached":30,"output":6,"tool":4,"total":60]]
        let stats:JSON=["type":"result","created_at":stamp,"result":["stats":["models":[
                        "a":["tokens":["prompt":100,"cached":40,"candidates":8,"thoughts":2]],
                        "b":["input":10,"cached":20,"output":5]]]]]
        let path=".gemini/tmp/demo/chats/session-"
        try write(path+"a.jsonl",[direct,direct,old,stats])
        let uuid=UUID().uuidString
        try write(path+uuid+".jsonl",[stats,stats])
        try write(".gemini/tmp/demo/chats/"+uuid+".jsonl",[stats,stats])
        try write(path+"c.json",[["timestamp":stamp,"usageMetadata":["totalTokenCount":true]]])
        let index=TokenIndex(root:root,cache:nil)
        var book=index.read()
        let codexSeries=book.series(.today,agent:.openAI,now:at)
        check(codexSeries.count(.openAI)==220 && codexSeries.nativeInput==180 && codexSeries.nativeOutput==40 &&
              codexSeries.cache==CacheSample(hit:110,miss:70) && !book.incomplete,
              "Codex totals, deltas, last-only events, cache aliases and archived mirrors count once")
        let claude=book.series(.today,agent:.claude,now:at)
        check(claude.count(.claude)==110 && claude.nativeInput==102 && claude.nativeOutput==8 &&
              claude.cache==CacheSample(hit:80,miss:20) && book.codeHistory.allSatisfy{$0.job.uncertain},
              "Claude Desktop retained lanes deduplicate Code messages and ignore workspace copies")
        let gemini=book.series(.today,agent:.gemini,now:at)
        check(gemini.count(.gemini)==265 && gemini.nativeInput==234 && gemini.nativeOutput==31 &&
              gemini.cache==CacheSample(hit:110,miss:124),
              "Gemini cache-inclusive and net input, tools, thoughts, model stats and repeated summaries")
        let day=Calendar.current.dateComponents([.year,.month,.day],from:at)
        let date=String(format:"%04d-%02d-%02d",day.year!,day.month!,day.day!)
        book.account=AccountTokens(["dailyUsageBuckets":[["startDate":date,"tokens":1000]]])
        let account=book.series(.week,agent:.openAI,now:at)
        check(account.count(.openAI)==1000 && account.localCodexCache && account.cache==codexSeries.cache &&
              account.nativeInput==nil && account.nativeOutput==nil,
              "Codex account totals only annotate matched dates with measured local cache")
        book.chat.hours[Int(at.timeIntervalSince1970)]=7
        let withChat=book.series(.today,agent:.gemini,now:at)
        check(withChat.count(.gemini)==272 && withChat.nativeInput==nil && withChat.nativeOutput==nil,
              "incomplete breakdowns are not presented as whole totals")
    }

    private static func checkDeletedSessionRetention(_ root:URL,at:Date,stamp:String,check:(Bool,String)->Void) throws {
        func write(_ rel:String,_ lines:[String]) throws -> URL {
            let url=root.appendingPathComponent(rel)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data((lines.joined(separator:"\n")+"\n").utf8).write(to:url)
            return url
        }
        let cache=root.appendingPathComponent("cache.plist")
        let archive=root.appendingPathComponent("archive.plist")
        let codexLine = #"{"timestamp":"\#(stamp)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":80,"output_tokens":20,"cached_input_tokens":50},"last_token_usage":{"input_tokens":80,"output_tokens":20,"cached_input_tokens":50}}}}"#
        let claudeLine = #"{"type":"assistant","timestamp":"\#(stamp)","message":{"id":"ret-msg-1","usage":{"input_tokens":15,"output_tokens":25,"cache_read_input_tokens":60}}}"#
        let agConv=UUID().uuidString
        let agLine = #"{"step_index":0,"source":"MODEL","type":"PLANNER_RESPONSE","created_at":"\#(stamp)","model":"gemini-test","input_tokens":10,"cache_read_tokens":30,"output_tokens":10}"#
        let codexFile=try write(".codex/sessions/2026/12/rollout-retain.jsonl",[codexLine])
        let claudeFile=try write(".claude/projects/demo/retain.jsonl",[claudeLine])
        let agDir=root.appendingPathComponent(".gemini/antigravity/brain/\(agConv)/.system_generated/logs")
        let agFile=try write(".gemini/antigravity/brain/\(agConv)/.system_generated/logs/transcript.jsonl",[agLine])
        let idx1=TokenIndex(root:root,cache:cache,archive:archive)
        let before=idx1.read()
        check(before.series(.today,now:at).count(.openAI)==100 && before.series(.today,now:at).count(.claude)==100 &&
              before.series(.today,now:at).count(.antigravity)==50,"archive baseline indexed cleanly")
        // Delete all three source files; archived totals must survive both in-memory and after cold restart!
        try fm.removeItem(at:codexFile)
        try fm.removeItem(at:claudeFile)
        try fm.removeItem(at:agDir)
        let afterDelete=idx1.read()
        check(afterDelete.series(.today,now:at).count(.openAI)==100 &&
              afterDelete.series(.today,now:at).count(.claude)==100 &&
              afterDelete.series(.today,now:at).count(.antigravity)==50 &&
              afterDelete.gravityTokens==50,
              "deleted Codex, Claude and Antigravity sessions retain historical totals in archive")
        let idx2=TokenIndex(root:root,cache:cache,archive:archive)
        let restarted=idx2.read()
        check(restarted.series(.today,now:at).count(.openAI)==100 &&
              restarted.series(.today,now:at).count(.claude)==100 &&
              restarted.series(.today,now:at).count(.antigravity)==50,
              "deleted-session archive survives cold restart")
        // Restore Codex to archived_sessions (same logical sessionKey) & copy Claude message to a new file: zero double-counting!
        _=try write(".codex/archived_sessions/rollout-retain.jsonl",[codexLine])
        _=try write(".claude/projects/demo/other-copy.jsonl",[claudeLine])
        _=try write(".gemini/antigravity/brain/\(agConv)/.system_generated/logs/transcript_full.jsonl",[agLine])
        let restored=idx2.read()
        check(restored.series(.today,now:at).count(.openAI)==100 &&
              restored.series(.today,now:at).count(.claude)==100 &&
              restored.series(.today,now:at).count(.antigravity)==50,
              "restored, relocated or mirrored sessions replace archive without double counting")
        _ = agFile
    }
}
private func checkHeatmap(_ zone:Calendar,_ now:Date,_ profile:TokenBook,_ check:(Bool,String)->Void) throws {
    let chart=profile.series(.year,agent:.openAI,now:now,calendar:zone,daily:true)
    check(chart.dates.count==365 && chart.unit == .day && chart.values.reduce(0,+)==48 &&
          chart.values.suffix(2)==[10,8] && chart.reported.filter{$0}.count==3,
          "annual heat cells follow account days without adding local counts")
    let day=zone.startOfDay(for:now)
    let prior=zone.date(byAdding:.day,value:-1,to:day)!
    let previousHour=Int(day.timeIntervalSince1970)-3600
    let changes=TokenBook(hours:[.claude:[previousHour:80,previousHour+3600:5,Int(prior.timeIntervalSince1970):20]])
    let spring=changes.series(.year,now:now,calendar:zone,daily:true)
    check(spring.dates.suffix(2)==[prior,day] && day.timeIntervalSince(prior)==23*3600 &&
          spring.values.suffix(2)==[100,5],"spring forward midnight and hourly readings map to local calendar days")
    let fall=zone.date(from:DateComponents(year:2024,month:11,day:3))!
    let end=zone.date(byAdding:.day,value:1,to:fall)!
    let start=zone.date(byAdding:.year,value:-1,to:end)!
    let first=Int(start.timeIntervalSince1970),last=Int(fall.timeIntervalSince1970)
    let events=TokenBook(hours:[.claude:[first-3600:321,first:0,last+3600:2,last+7200:3,last+86400:1,last+90000:132]])
    let leap=events.series(.year,now:fall,calendar:zone,daily:true)
    check(leap.dates.count==366 && leap.dates.first==start && leap.values.last==6 &&
          leap.reported.first==true && leap.reported[1]==false && leap.count(nil)==6 &&
          leap.dates.allSatisfy{zone.startOfDay(for:$0)==$0},
          "leap year, repeated autumn hour, measured zero and unreported day remain distinct")
    let provider:ProviderHistory=[.deepseek:[last:ProviderBucket(tokens:120,dailyTokens:120)]]
    let filtered=events.series(.year,now:fall,calendar:zone,providers:provider,selected:.deepseek,daily:true)
    check(filtered.values.last==120 && filtered.values.reduce(0,+)==120 && filtered.count(nil)==126 &&
          filtered.reported.filter{$0}.count==1 && filtered.dailyOnly==0,"provider heat uses daily statements once without changing other service totals")
    let month=events.series(.year,now:fall,calendar:zone)
    check(month.unit == .month && month.values.reduce(0,+)==6 && month.reported.isEmpty &&
          profile.series(.all,now:now,calendar:zone,daily:true).unit == .month,
          "other annual charts and multi-year overviews stay compact")
}

private func checkOutputRate(_ home:URL,check:(Bool,String)->Void) throws {
    typealias Mark=OutputWindow.Mark
    let now=Date(),start=now.addingTimeInterval(-8)
    func date(_ seconds:Double)->Date {now.addingTimeInterval(seconds)}
    func stamp(_ seconds:Double)->Double {date(seconds).timeIntervalSince1970}
    func write(_ path:String,_ records:[JSON]) throws -> String {
        let file=home.appendingPathComponent(path)
        try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        var payload=Data()
        for row in records {
            payload.append(try JSONSerialization.data(withJSONObject:row))
            payload.append(10)
        }
        try payload.write(to:file,options:.atomic)
        return file.path
    }
    func codex(_ t:Double,_ n:Int?,last:Int?=nil)->JSON {
        var info=JSON()
        if let n {info["total_token_usage"]=["input_tokens":n*4,"output_tokens":n,"cached_input_tokens":n]}
        if let last {info["last_token_usage"]=["input_tokens":400,"output_tokens":last,"reasoning_output_tokens":last/2]}
        return ["timestamp":stamp(t),"type":"event_msg","payload":["type":"token_count","info":info]]
    }
    let stream=OutputTail(home:home,agents:Set(Agent.allCases),deep:true,since:start)
    var window=OutputWindow(since:start)
    let lane=".codex/sessions/rollout-one.jsonl"
    let path=try write(lane,[codex(-9,10000,last:500)])
    window.update(stream.read([path],now:now),now:now)
    check(window.rate()==nil,"live output does not replay the first historical counter")
    let records=[codex(-7,10020,last:20),codex(-6,10020,last:20),codex(-5,10070),
                 codex(-4,30,last:30),codex(-3,10070,last:50)]
    _=try write(lane,records)
    window.update(stream.read([path,path],now:now),now:now)
    check(window.rate(.native(.openAI))==7 && window.rate()==7,
          "Codex live deltas exclude inputs, cached reads, repeated counters and counter resets")
    _=try write(lane,records)
    let extra=try write(".codex/sessions/rollout-two.jsonl",[codex(-5,5000),codex(-3,5020,last:20)])
    let mirrored=try write(".codex/archived_sessions/rollout-two.jsonl",[codex(-3,5020,last:20)])
    let last=try write(".codex/sessions/rollout-three.jsonl",[codex(-3,nil,last:10),codex(-2,6000,last:10)])
    window.update(stream.read([path,mirrored,extra,last],now:now),now:now)
    check(window.rate()==10,"concurrent Codex lanes skip rewrites, archived mirrors and last-only catch-up")
    let out=try FileHandle(forWritingTo:URL(fileURLWithPath:path))
    try out.seekToEnd()
    try out.write(contentsOf:JSONSerialization.data(withJSONObject:codex(-1,10100,last:30)))
    check(stream.read([path],now:now).isEmpty,"incomplete output records wait for a newline")
    try out.write(contentsOf:Data([10]));try out.close()
    window.update(stream.read([path],now:now),now:now)
    check(window.rate()==13,"a complete appended output record is counted once")

    let counter=try write(".codex/sessions/rollout-total.jsonl",[["timestamp":stamp(-1),"type":"event_msg",
        "payload":["type":"token_count","info":["last_token_usage":["total_tokens":600],"model_context_window":2048]]]])
    let marks=stream.read([counter],now:now)
    check(marks.count==1 && marks.first?.count==0 && marks.first?.total==600 && marks.first?.capacity==2048 &&
          stream.read([counter],now:now).isEmpty,"Codex total-only records feed burn and context exactly once without inventing output")
    func claude(_ t:Double,_ id:String,_ model:String,_ output:Int)->JSON {
        ["type":"assistant","timestamp":stamp(t),"message":["id":id,"model":model,
            "usage":["input_tokens":5000,"cache_read_input_tokens":800,"output_tokens":output]]]
    }
    let logs=[claude(-9,"m","claude-test",150),claude(-4,"m","claude-test",170),
              claude(-2,"m","claude-test",180),claude(-1,"x","other-model",1000),
              claude(-1,"d","deepseek-test",60)]
    let cl=try write(".claude/projects/demo/session.jsonl",logs)
    let mirror=try write(".claude/transcripts/session.jsonl",logs)
    window.update(stream.read([cl,mirror],now:now),now:now)
    check(window.rate(.native(.claude))==3 && window.rate(.provider(.deepseek))==6 && window.rate()==22,
          "Claude streamed deltas use explicit model identity and do not replay pre-connection or mirrored output")
    window.update([Mark(source:.provider(.deepseek),id:ProviderEvent.deepID("d"),at:date(-0.2),count:60),
                   Mark(source:.harness,id:"s1",at:date(-0.5),count:40)],now:now)
    check(window.rate()==22,"DeepSeek relay and Claude response IDs deduplicate, shared Harness coverage is conservative")

    let msg:JSON=["timestamp":stamp(-2),"type":"gemini","id":"m","tokens":["input":70,"output":16,"thoughts":4]]
    let foreign=msg.merging(["model":"claude-test","id":"other"]){_,new in new}
    let chat=try write(".gemini/tmp/demo/chats/session-xyz.json",[["messages":[msg,msg,foreign]]])
    let ag=".gemini/antigravity/brain/"+UUID().uuidString+"/.system_generated/logs/"
    let step:JSON=["step_index":1,"type":"PLANNER_RESPONSE","source":"MODEL","model":"gemini-test",
                   "created_at":stamp(-2),"input_tokens":20,"cache_read_tokens":400,"output_tokens":10]
    let gravity=try write(ag+"transcript.jsonl",[step])
    let full=try write(ag+"transcript_full.jsonl",[step])
    let stats=try write(".gemini/tmp/demo/chats/session-other.jsonl",[["timestamp":stamp(-1),"stats":["output":999]]])
    window.update(stream.read([chat,gravity,full,stats],now:now),now:now)
    check(window.rate(.native(.gemini))==2 && window.rate(.native(.antigravity))==1 && window.rate()==25,
          "Gemini and Antigravity count distinct measured outputs independently, excluding terminal summaries and mirrored steps")
    var fresh=OutputWindow(since:now)
    fresh.update(stream.read([chat],now:now),now:now)
    check(fresh.rate()==nil,"reopening a live view never imports previously recorded output")
    window.update([],now:date(8.5))
    check(window.rate(.native(.claude))==nil && window.rate(.native(.openAI))==3 &&
          window.rate(.native(.gemini))==nil && window.rate(.native(.antigravity))==nil,
          "rate expires per sample and per client independently")
    window.update([],now:date(10))
    check(window.rate()==nil && window.deadline==nil,"no frozen last rate and no scheduled updates while idle")

    let monitor=OutputMonitor(home:home)
    monitor.watch([.openAI])
    let active=try FileHandle(forWritingTo:URL(fileURLWithPath:path))
    try active.seekToEnd()
    let logged=Date()
    let row=codex(logged.timeIntervalSince(now),20000,last:120)
    try active.write(contentsOf:JSONSerialization.data(withJSONObject:row)+Data([10]))
    monitor.modified([path])
    monitor.modified([path])
    let deadline=logged.addingTimeInterval(2)
    while monitor.rate()==nil && Date()<deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.02))
    }
    check(monitor.rate(.openAI)==12,"a coalesced open rollout write is visible before close and counted once")
    try active.close()
    monitor.watch([],providers:[.kimi,.minimax,.deepseek])
    let time=Date().addingTimeInterval(0.005)
    Thread.sleep(forTimeInterval:0.01)
    let task=ProviderTurn(provider:.kimi,id:"k",start:nil,at:time,state:.done,tokens:3012,
                          outputs:[.init(id:"u",at:time,count:12)])
    monitor.sample(task);monitor.sample(task)
    monitor.sample(.init(provider:.minimax,id:"mm",start:nil,at:time,state:.done,tokens:200))
    monitor.request(.init(id:"api",date:time,total:130,output:30))
    check(monitor.rate(provider:.kimi)==1.2 && monitor.rate(provider:.minimax)==nil && monitor.rate()==4.2,
          "provider samples never substitute a task total for measured output")
    monitor.watch([],providers:[.glm])
    monitor.sample(task)
    check(monitor.rate()==nil,"disabled and switched providers cannot leave stale output")
    monitor.stop()
    let burn=OutputWindow.Source.native(.openAI)
    var usage=OutputWindow(since:start,interval:60)
    usage.update([Mark(source:burn,id:"x",at:now,count:500),Mark(source:burn,id:"x",at:now,count:500)],now:now)
    usage.update([Mark(source:burn,id:"x",at:date(8),count:600)],now:date(8))
    check(usage.rate(burn)==10,"minute burn consumes each total increment once")
    usage.update([],now:date(60))
    check(usage.totals[burn]==100,"minute burn expires old increments independently")
    usage.update([],now:date(68))
    check(usage.rate()==nil && usage.deadline==nil,"minute burn stops while idle")
    monitor.watch([],providers:[.grok])
    Thread.sleep(forTimeInterval:0.005)
    let instant=Date()
    let event=ProviderTurn(provider:.grok,id:"turn",start:instant,at:instant,state:.running,tokens:4500,
                           contextUsed:2048,contextLimit:8192)
    monitor.sample(event);monitor.sample(event)
    check(monitor.rate()==nil && monitor.perMinute(.provider(.grok))==4500,"total-only provider gets tok/min, never output")
    check(monitor.context(.provider(.grok))?.free==6144,"context capacity is independent of subscription and burn")
    monitor.stop()

    // Phase 2 timed per-request tok/s verification (Codex, Claude, Antigravity, Gemini CLI)
    let timedStream=OutputTail(home:home,agents:Set(Agent.allCases),deep:true,since:now.addingTimeInterval(-10))
    var timedWindow=OutputWindow(since:now.addingTimeInterval(-10))
    let timedCodex=try write(".codex/sessions/rollout-timed.jsonl",[
        ["timestamp":stamp(-4.0),"type":"event_msg","payload":["type":"task_started","turn_id":"t1"]],
        codex(-2.0,300,last:300)
    ])
    let timedMarks=timedStream.read([timedCodex],now:now)
    timedWindow.update(timedMarks,now:now)
    check(abs((timedWindow.rate(.native(.openAI)) ?? 0)-150)<0.5,
          "timed Codex generation uses real request duration (300 tok / 2s = 150 tok/s) instead of fixed 10s window")
    let timedClaude=try write(".claude/projects/demo/timed.jsonl",[
        ["type":"user","timestamp":stamp(-5.0),"message":["content":"hi"]],
        claude(-3.0,"tm1","claude-sonnet-4",200),
        claude(-1.0,"tm1","claude-sonnet-4",400)
    ])
    timedWindow.update(timedStream.read([timedClaude],now:now),now:now)
    check(abs((timedWindow.rate(.native(.claude)) ?? 0)-100)<0.5,
          "timed Claude streaming computes true tok/s across user start and streamed chunks (400 tok / 4s = 100 tok/s)")
    let timedGem=try write(".gemini/tmp/demo/chats/session-timed.json",[[
        "messages":[
            ["type":"user","timestamp":stamp(-4.0)],
            ["type":"gemini","id":"g1","timestamp":stamp(-1.5),"tokens":["input":100,"output":250]]
        ]
    ]])
    timedWindow.update(timedStream.read([timedGem],now:now),now:now)
    check(abs((timedWindow.rate(.native(.gemini)) ?? 0)-100)<0.5,
          "timed Gemini CLI generation measures real user-to-reply tok/s (250 tok / 2.5s = 100 tok/s)")
    var spikeWindow=OutputWindow(since:now.addingTimeInterval(-10))
    spikeWindow.update([Mark(source:.native(.openAI),id:"skew",at:date(-1),count:10_000,duration:0.2)],now:now)
    check(spikeWindow.rate(.native(.openAI))==1000,
          "implausible clock-skew tok/s spikes (>2500 tok/s) safely fall back to rolling window")

    // Antigravity long-thinking step (created_at 17s before flush mtime) + context across native clients
    let agCtxDir=".gemini/antigravity/brain/"+UUID().uuidString+"/.system_generated/logs/"
    let longStep:JSON=["step_index":10,"type":"PLANNER_RESPONSE","source":"MODEL","model":"gemini-4-neon-xhigh",
                       "created_at":stamp(-17.0),"input_tokens":4000,"cache_read_tokens":136_000,"output_tokens":1700]
    let agLong=try write(agCtxDir+"transcript.jsonl",[
        ["step_index":9,"type":"GENERIC","status":"DONE","created_at":stamp(-17.0)],
        longStep
    ])
    let agStream=OutputTail(home:home,agents:Set(Agent.allCases),deep:true,since:now.addingTimeInterval(-20))
    let agMarks=agStream.read([agLong],now:now)
    var agWindow=OutputWindow(since:now.addingTimeInterval(-20))
    agWindow.update(agMarks,now:now)
    check(abs((agWindow.rate(.native(.antigravity)) ?? 0)-100)<12 &&
          agMarks.first?.contextUsed==141_700 && agMarks.first?.capacity==1_048_576,
          "Antigravity long-thinking steps compute real tok/s from created_at to flush mtime and expose 1M context window")

    // Claude Code, Gemini CLI & Antigravity context seeding via latestContexts (zero fake tok/s)
    let claudeCtx=try write(".claude/projects/ctx/session.jsonl",[
        ["type":"assistant","timestamp":stamp(-300),"message":["id":"ctx-c","model":"claude-opus-4-6",
            "usage":["input_tokens":40_000,"cache_read_input_tokens":60_000,"output_tokens":500]]]
    ])
    let gemCtx=try write(".gemini/tmp/ctx/chats/session-ctx.json",[[
        "messages":[["timestamp":stamp(-240),"type":"gemini","model":"gemini-2.5-pro","id":"ctx-g",
                     "tokens":["input":200_000,"output":4000]]]
    ]])
    _=claudeCtx; _=gemCtx
    let seedStream=OutputTail(home:home,agents:Set(Agent.allCases),deep:false,since:now)
    let seeded=seedStream.latestContexts(now:now)
    check(seeded.allSatisfy{$0.contextOnly && $0.count==0},
          "latestContexts seeds contextOnly marks with zero fabricated output rate")
    let seededBySource=Dictionary(seeded.map{($0.source,$0)},uniquingKeysWith:{$0.at>$1.at ? $0:$1})
    check(seededBySource[.native(.antigravity)]?.capacity==1_048_576 &&
          seededBySource[.native(.claude)]?.capacity==200_000 &&
          seededBySource[.native(.claude)]?.contextUsed==100_500 &&
          seededBySource[.native(.gemini)]?.capacity==1_048_576 &&
          ModelContextWindow.limit(for:"claude-sonnet-4-6[1m]")==1_000_000 &&
          ModelContextWindow.limit(for:"claude-opus-4-6",used:250_000)==1_000_000 &&
          ModelContextWindow.limit(for:"unknown-custom-model")==nil,
          "Antigravity, Claude Code, and Gemini CLI seed accurate model context limits while unknown models stay nil")
}
