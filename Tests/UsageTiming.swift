import Foundation

@main
struct UsageTiming {
    static func main() {
        func require(_ truth:Bool,_ what:String) {precondition(truth, what);print("PASS",what)}
        let initial=Date(timeIntervalSince1970:1798645000)
        func tick(_ delta:TimeInterval)->Date {initial.addingTimeInterval(delta)}
        var pulls=UsageSchedule()
        require(pulls.next==nil,"no polling without tasks")
        pulls.update(active:["A"],ended:[],now:tick(0))
        require(pulls.take(now:tick(0.5)) == .start,"start once")
        pulls.update(active:["A","B"],ended:[],now:tick(1))
        require(pulls.take(now:tick(4))==nil,"concurrent tasks share cadence")
        require(pulls.take(now:tick(8.5)) == .periodic,"eight second interval")
        pulls.update(active:["B"],ended:["A"],now:tick(9))
        pulls.update(active:[],ended:["A","B"],now:tick(9.3))
        require(pulls.take(now:tick(10))==nil && pulls.take(now:tick(11.6)) == .finish,"coalesce a burst of completions")
        pulls.update(active:[],ended:["A","B"],now:tick(15))
        require(pulls.next==nil,"end stops all timers and deduplicates")
        pulls.update(active:[],ended:["fast"],now:tick(18))
        require(pulls.take(now:tick(20)) == .finish && pulls.next==nil,"short task without a sampled start")
        pulls.update(active:["C"],ended:[],now:tick(24))
        require(pulls.take(now:tick(25)) == .start,"new round")
        pulls.report(success:false,now:tick(25),retryAfter:60)
        pulls.update(active:[],ended:["C"],now:tick(28))
        require(pulls.take(now:tick(35))==nil && pulls.take(now:tick(85)) == .finish,"backoff respects server retry and preserves final read")
        pulls.report(success:true,now:tick(86))
        require(pulls.next==nil,"no tail polling")
        guard CommandLine.arguments.contains("--replay") else {return}
        let dir=URL(fileURLWithPath:home+"/Library/Caches/com.google.GeminiMacOS/Logs/")
        var initialCount=0,endedCount=0,reads=0,finals=0
        for log in ((try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)) ?? []).filter({$0.lastPathComponent.hasPrefix("diagnostic")}).sorted(by:{$0.lastPathComponent<$1.lastPathComponent}).suffix(4) {
            var plan=UsageSchedule()
            let events=GeminiEvents()
            let fmt=DateFormatter()
            fmt.locale=Locale(identifier:"en_US_POSIX")
            fmt.dateFormat="yyyyMMdd-HHmmss.SSS"
            let stream=Tail()
            func replay(_ limit:Date) {
                while let due=plan.next,due<=limit {
                    guard let reason=plan.take(now:due) else {break}
                    reads+=1
                    if reason == .finish {finals+=1}
                }
            }
            stream.scan(log.path,maxBytes:8*1024*1024) { line in
                guard line.contains("[Stream]"),line.contains("commitRequest") || line.contains("isMessageTreeCompleted=true") || line.contains("Loop exited"),let time=fmt.date(from:String(line.prefix(19))) else {return}
                replay(time)
                let before=events.running.count
                events.consume(line)
                if events.running.count>before {initialCount+=1}
                endedCount+=events.events.count
                plan.update(active:Set(events.running.map(\.id)),ended:Set(events.events.map{$0.job.id}),now:time)
                events.events.removeAll()
            }
            if events.running.count==0 {replay(.distantFuture)}
            print("Unresolved streams",events.running.count,"scheduled after last",plan.next != nil)
        }
        print("Real log events",initialCount,endedCount,"simulated pulls",reads,"finish pulls",finals)
    }
}
