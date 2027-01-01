import Foundation

func checkClaudeTokens(_ check:(Bool,String)->Void) throws {
    let now=Date().addingTimeInterval(-3600),end=now.addingTimeInterval(600)
    func point(_ pct:Double,_ seconds:Double,_ plan:String?=nil,_ reset:Date?=nil,_ org:String?=nil)->ClaudeReading {
        let t=now.addingTimeInterval(seconds)
        var sample:JSON=["t":Int64(t.timeIntervalSince1970*1000),
                         "u":["seven_day":["utilization":pct,"resets_at":(reset ?? end).timeIntervalSince1970]]]
        sample["subscription_type"]=plan
        sample["org"]=org
        return ClaudeReading(sample)!
    }
    func chat(_ start:Double,_ finish:Double,_ status:End = .done,_ id:String="desktop")->ResultEvent {
        let job=Job(id:id,agent:.claude,title:"",start:now.addingTimeInterval(start))
        return ResultEvent(job:job,end:status,at:now.addingTimeInterval(finish))
    }
    let first=chat(10,30),next=chat(40,50),base=point(17,0),one=point(18,60)
    for (name,total) in [("Pro",8_180_000),("Max",40_900_000),("Ultra",80_800_000)] {
        var ledger=ClaudeLedger()
        ledger.record([base],plan:name,events:[first])
        check(ledger.totals()==ChatTotals(),"Claude \(name) first sample is a baseline")
        ledger.record([base,one],plan:name)
        let result=ledger.totals()
        check(result.turns[first.job.start]==total && result.hours.values.reduce(0,+)==total,
              "Claude \(name) correct weekly basis")
        let data=try PropertyListEncoder().encode(ledger)
        ledger=try PropertyListDecoder().decode(ClaudeLedger.self,from:data)
        check(!ledger.record([base,one],plan:name,events:[first]) && ledger.totals()==result,
              "Claude \(name) replay across restart")
        ledger.record([point(18,70),point(17,80),point(30,40)],plan:name)
        check(ledger.totals()==result,"Claude stable, lower and older readings never replay")
    }
    for plan:String? in ["Free","Team","Enterprise",nil] {
        var other=ClaudeLedger()
        other.record([base,one],plan:plan,events:[first])
        check(other.totals().hours.isEmpty,"no invented rate for \(plan ?? "missing") Claude membership")
    }
    var free=ClaudeLedger()
    check(!free.record([],plan:"Free",events:[first]),"free chat needs no ledger writes")
    free.record([base,one],plan:"Pro")
    check(free.totals()==ChatTotals(),"upgrading from Free never charges an earlier reply")
    check(!free.record([point(18,70)],plan:"Pro"),"unchanged utilization avoids persistent writes")
    var switched=ClaudeLedger()
    switched.record([point(0,0,"Pro",nil,"a"),point(1,35,"Pro",nil,"a")],plan:"Pro",events:[first])
    let saved=try PropertyListEncoder().encode(switched)
    switched=try PropertyListDecoder().decode(ClaudeLedger.self,from:saved)
    switched.record([point(69,38,"Pro",nil,"b")],plan:"Pro")
    switched.record([point(70,60,"Pro",nil,"b")],plan:"Pro",events:[next])
    check(switched.totals().turns==[first.job.start:8_180_000,next.job.start:8_180_000],
          "organization switch with the same weekly reset establishes a fresh baseline")
    var ledger=ClaudeLedger()
    ledger.record([base,one],plan:"Pro",events:[chat(0,55,.stop),chat(0,53,.fail),chat(2,52,.done,"cc:log")])
    check(ledger.totals().turns.isEmpty,"no chat conversion for Code-only, stopped or failed tasks")
    let at=now.addingTimeInterval(20)
    ledger.record([one],plan:"Pro",events:[next,first,next],code:[at:100_001])
    let amounts=ledger.totals().turns
    check(amounts[first.job.start]==4_040_000 && amounts[next.job.start]==4_039_999,
          "delayed chat events split only residual usage with integer remainder")
    ledger.record([one],plan:"Pro",code:[at:200_000])
    check(ledger.totals().turns.values.reduce(0,+)==7_980_000,"reconcile a late Code log once")
    var book=TokenBook()
    let hour=Int(Calendar.current.dateInterval(of:.hour,for:at)!.start.timeIntervalSince1970)
    book.hours[.claude]=[hour:200_000]
    book.claudeChat=ledger.totals()
    let code=chat(10,40,.done,"cc:actual").job
    book.turns[code.id]=200_000
    check(book.tokens(for:first.job)==3_990_000 && book.tokens(for:code)==200_000 && code.app=="Claude Code",
          "chat and Code share a timestamp but not task amounts")
    for span in TokenSpan.allCases {
        let s=book.series(span,agent:.claude,now:at)
        check(s.count(nil)==8_180_000 && s.count(.claude)==8_180_000 && s.values.reduce(0,+)==8_180_000,
              "Claude combined overview and chart \(span)")
    }
    ledger.record([one],plan:"Pro",code:[at:15_000_000])
    check(ledger.totals().turns.isEmpty,"Code measurements can exceed the rounded quota increment")
    var fine=ClaudeLedger()
    fine.record([base,point(17.01,60)],plan:"Pro",events:[first,next])
    check(fine.totals().hours.values.reduce(0,+)==81_800,"preserve fractional percent under one display point")
    fine.record([point(18.01,90,"Max")],plan:"Max",events:[chat(65,85)])
    check(fine.totals().turns[first.job.start]==40_900 && fine.totals().turns[now.addingTimeInterval(65)]==40_900_000,
          "a new Claude tier never rewrites older tasks")
    let later=end.addingTimeInterval(7*86400)
    fine.record([point(1,660,"Ultra",later)],plan:"Ultra",events:[chat(605,654)])
    check(fine.totals().hours.values.reduce(0,+)==81_800+40_900_000+80_800_000,
          "new Claude week retains history without repeating old percentages")
    var huge=ClaudeLedger()
    huge.record([point(0,0),point(100,60)],plan:"Ultra",events:[first])
    check(huge.totals().turns[first.job.start]==8_080_000_000,"full Ultra week uses 64-bit math")
    var codeLog=ClaudeLog()
    func send(_ role:String,_ offset:Double,_ body:JSON) {
        codeLog.accept(["type":role,"timestamp":now.addingTimeInterval(offset).timeIntervalSince1970,"message":body])
    }
    send("user",0,["content":"test"])
    send("assistant",1,["id":"1","usage":["input_tokens":10,"output_tokens":2]])
    send("assistant",2,["id":"1","usage":["input_tokens":10,"output_tokens":4]])
    send("user",3,["content":[["type":"tool_result"]]])
    send("assistant",4,["id":"2","usage":["input_tokens":2,"cache_read_input_tokens":3,"cache_creation_input_tokens":5]])
    send("user",5,["content":[["type":"text"]]])
    send("assistant",6,["id":"3","usage":["output_tokens":1]])
    send("assistant",7,["id":"4","usage":["output_tokens":true]])
    let calls=codeLog.calls
    check(calls.map(\.amount)==[14,10,1] && calls.first?.start==calls[1].start && calls[2].start != calls[0].start,
          "Code groups tools by real user turns, rejects invalid data and replaces streaming updates")
    send("assistant",8,["id":"5","usage":["input_tokens":100,"output_tokens":1]])
    send("assistant",9,["id":"5","usage":["input_tokens":10,"cache_read_input_tokens":80,"cache_creation_input_tokens":10]])
    send("assistant",10,["id":"5","usage":["input_tokens":100,"output_tokens":9]])
    let merged=codeLog.calls.last
    check(merged?.amount==109 && merged?.split==NativeSplit(input:100,output:9) &&
          merged?.cache==CacheSample(hit:80,miss:20) && merged?.observedStart==true,
          "Claude streaming input, output and detailed cache snapshots use compatible units")
}
