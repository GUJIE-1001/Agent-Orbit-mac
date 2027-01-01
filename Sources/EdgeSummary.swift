import Foundation

// A read-only view over the same in-memory counters as the task list and
// token chart. The edge panel uses a calendar month, not a trailing month.
struct EdgeSummary {
    struct QuotaRow {
        let title:String
        let left:Double
        let reset:Date?
    }
    struct Session {
        let service:ServiceCard
        let title:String
        let running:Bool
        let symbol:String
        let time:Date
        let tokens:Int?
        let rate:String?
    }
    let plan:String?
    let updated:Date?
    let limits:[QuotaRow]
    let sessions:[Session]
    let active:Int
    let today:Int?
    let month:Int?
    let cache:String?

    var cardHeight:CGFloat {
        let extra:CGFloat=(limits.isEmpty ? 0:65)+(cache==nil ? 75:98)
        return 99+CGFloat(max(1,sessions.count))*40+extra
    }

    enum Content {case all,sessions,allowance}
    init(_ c:Controller,card:ServiceCard?,content:Content = .all,extras:Bool=false) {
        var rows=[(Int,QuotaRow)]()
        func priority(_ minutes:Int)->Int {minutes==300 ? 0:minutes==10080 ? 1:2}
        switch card {
        case .native(let a):
            let quota=c.overviewQuota(a)
            plan=c.membership(a)
            updated=quota?.date
            for window in quota?.limits(a) ?? [] {
                rows.append((priority(window.minutes),QuotaRow(title:window.label,left:Double(window.left),reset:window.reset)))
            }
        case .provider(let id):
            let reading=c.providers.readings[id]
            plan=reading?.plan
            updated=reading?.date ?? (id == .deepseek ? c.providers.platformHistoryDate:nil)
            for window in (extras ? reading?.validWindows:reading?.quotaWindows) ?? [] {
                rows.append((window.auxiliary ? 3:priority(window.minutes),
                             QuotaRow(title:window.label,left:window.left,reset:window.reset)))
            }
        case nil:plan=nil;updated=nil
        }
        limits=rows.sorted{$0.0<$1.0}.map(\.1)
        if content == .sessions {today=nil;month=nil;cache=nil}
        else {(today,month,cache)=Self.totals(c,card:card)}
        if content == .allowance {active=0;sessions=[];return}
        func matches(_ item:TaskItem)->Bool {
            guard let card else {return true}
            switch item {
            case .native(let job,_):return card == .native(job.agent)
            case .provider(let task):return card == .provider(task.provider)
            }
        }
        let running=c.taskItems(false).filter(matches)
        active=running.count
        var latest=[Session]()
        for item in running.sorted(by:{($0.start ?? .distantPast)>($1.start ?? .distantPast)}) {
            if let row=Self.session(c,item) {latest.append(row)}
            if latest.count==3 {break}
        }
        if latest.count<3 {
            for item in c.taskItems(true) where matches(item) {
                guard let row=Self.session(c,item) else {continue}
                latest.append(row)
                if latest.count==3 {break}
            }
        }
        sessions=latest
    }

    private static func session(_ c:Controller,_ item:TaskItem)->Session? {
        guard let time=item.end ?? item.start,time.timeIntervalSince1970>=946684800 else {return nil}
        let title:String,tokens:Int?,measured:Bool,symbol:String,service:ServiceCard
        switch item {
        case .native(let job,let result):
            service = .native(job.agent)
            switch result?.end {
            case .done:symbol="checkmark.circle"
            case .fail:symbol="exclamationmark.circle"
            case .stop:symbol="stop.circle"
            case .unknown:symbol="circle"
            case nil:symbol="circle.dotted"
            }
            title=job.displayTitle
            // A rounded change in subscription usage cannot establish the
            // cost or throughput of an individual desktop chat reply.
            tokens=job.agent == .openAI || job.isGravity || job.isClaudeCode ? c.tokens(for:job):nil
            measured = !job.uncertain
        case .provider(let task):
            service = .provider(task.provider)
            switch task.state {
            case .done:symbol="checkmark.circle"
            case .failed:symbol="exclamationmark.circle"
            case .cancelled:symbol="stop.circle"
            case .permission:symbol="lock.shield"
            case .question:symbol="questionmark.circle"
            default:symbol="circle.dotted"
            }
            title=task.name+" · "+task.status
            tokens=task.tokens
            measured=task.source != .window && task.source != .browser
        }
        let speed=taskConsumptionRate(tokens,from:item.start,to:item.end,measured:measured)
        return Session(service:service,title:title,running:item.end==nil,symbol:symbol,time:time,tokens:tokens,
                       rate:speed.map{String($0.dropLast(" tok/s".count)).replacingOccurrences(of:"K",with:"k")})
    }

    private static func totals(_ c:Controller,card:ServiceCard?)->(day:Int?,month:Int?,cache:String?) {
        let calendar=Calendar.current,now=Date()
        guard let day=calendar.dateInterval(of:.day,for:now),
              let month=calendar.dateInterval(of:.month,for:now) else {return (nil,nil,nil)}
        let start=Int(month.start.timeIntervalSince1970),today=Int(day.start.timeIntervalSince1970)
        let end=Int(day.end.timeIntervalSince1970)
        var d:Int?,m:Int?,sample=CacheSample(),complete=true
        func add(_ t:Int,_ n:Int,_ cache:CacheSample?,covered:Bool) {
            if t>=today {d=(d ?? 0)+n}
            m=(m ?? 0)+n
            if let cache {sample=sample+cache}
            if !covered && n>0 {complete=false}
        }
        func provider(_ rows:[Int:ProviderBucket]) {
            for (time,b) in rows where time>=start && time<end {
                let covered=(b.requests>0 && b.measured==b.requests) ||
                    (b.input+b.output==b.tokens && b.cache.hit+b.cache.miss==b.input)
                add(time,b.tokens,b.cache,covered:covered)
            }
        }
        let book=c.book
        for a in c.services.native where card==nil || card == .native(a) {
            // A Codex profile substitutes for local history. Today's counter
            // always stays local, exactly as it does on the dashboard.
            let profile=a == .openAI && book.account?.latest != nil ? book.account:nil
            let cutoff=profile?.latest.flatMap{calendar.dateInterval(of:.day,for:$0)?.end}
                .map{Int($0.timeIntervalSince1970)} ?? start
            if let profile {
                for (time,n) in profile.days where time>=start && time<end {
                    m=(m ?? 0)+n
                    if n>0 {complete=false}
                }
            }
            for (time,n) in book.hours[a] ?? [:] where time>=start && time<end {
                let cache=book.caches[a]?[time]
                // In particular, on the first day of a month the profile
                // may still end in the previous month. Only take local days
                // strictly beyond its last reported date.
                if let profile,time<cutoff {
                    if time>=today {d=(d ?? 0)+n}
                    if let cache {
                        let date=calendar.startOfDay(for:Date(timeIntervalSince1970:Double(time)))
                        if (profile.days[Int(date.timeIntervalSince1970)] ?? 0)>0 {sample=sample+cache}
                    }
                } else {
                    let split=book.splits[a]?[time]
                    let covered=split.map{$0.input+$0.output==n && $0.input==(cache?.hit ?? 0)+(cache?.miss ?? 0)} ?? false
                    add(time,n,cache,covered:covered)
                }
            }
            if a == .gemini || a == .claude {
                let chat=a == .gemini ? book.chat:book.claudeChat
                for (time,n) in chat.hours where time>=start && time<end {add(time,n,nil,covered:false)}
            }
            if a == .claude,c.providers.modes[.deepseek]==nil {provider(book.deepHours)}
        }
        // ProviderHub already reconciled local, relay and platform readings.
        // Package totals have no reliable day and must not enter this sum.
        for (id,rows) in c.providers.history where card==nil || card == .provider(id) {provider(rows)}
        let label=sample.rate.map{value in
            let percent=value>0 && value<0.1 ? "<0.1%":value>99.9 && value<100 ? ">99.9%":sample.percent
            return percent+(complete ? "":tr(" · 部分"," · Partial"))
        }
        return (d,m,label)
    }
}
