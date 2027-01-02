import Foundation
import CryptoKit

enum TokenSpan:Int,CaseIterable {
    case today,week,month,year,all
    var label:String {
        switch self {
        case .today:return tr("今天","Today")
        case .week:return tr("近 7 天","7 days")
        case .month:return tr("近 1 个月","1 month")
        case .year:return tr("近 1 年","1 year")
        case .all:return tr("全部","All time")
        }
    }
}

// Account dates are calendar labels. Parsing them as UTC instants shifts the
// chart a day to the left west of Greenwich. Keep the profile in memory only.
struct AccountTokens:Equatable {
    let lifetime:Int?
    let days:[Int:Int]
    let latest:Date?
    let partial:Bool

    init?(_ result:JSON,calendar:Calendar = .current) {
        func count(_ value:Any?)->Int? {
            guard let x=value as? NSNumber,CFGetTypeID(x) != CFBooleanGetTypeID(),
                  let n=x as? Int,(0...1_000_000_000_000_000).contains(n) else {return nil}
            return n
        }
        lifetime=count((result["summary"] as? JSON)?["lifetimeTokens"])
        var c=Calendar(identifier:.gregorian)
        c.timeZone=calendar.timeZone
        var rows=[Int:Int](),sum=0
        for row in result["dailyUsageBuckets"] as? [JSON] ?? [] {
            guard let label=row["startDate"] as? String,label.utf8.count==10,
                  let n=count(row["tokens"]) else {continue}
            let parts=label.split(separator:"-",omittingEmptySubsequences:false)
            guard parts.count==3,parts[0].count==4,parts[1].count==2,parts[2].count==2,
                  let y=Int(parts[0]),(2000...2100).contains(y),let m=Int(parts[1]),let d=Int(parts[2]) else {continue}
            let dc=DateComponents(year:y,month:m,day:d)
            guard dc.isValidDate(in:c),let date=c.date(from:dc) else {continue}
            let key=Int(date.timeIntervalSince1970)
            guard rows[key]==nil,sum<=Int.max/4-n else {continue}
            rows[key]=n
            sum+=n
        }
        guard lifetime != nil || !rows.isEmpty else {return nil}
        days=rows
        latest=rows.keys.max().map{Date(timeIntervalSince1970:Double($0))}
        partial=lifetime.map{$0 != sum} ?? false
    }
}

// A breakdown is useful only when its sum covers the entire selection.
// Chat estimates and totals-only rollouts leave these buckets empty.
struct NativeSplit:Codable,Equatable {
    var input=0,output=0
    // Input includes cache reads. An absent read counter is not a measured zero.
    static func gravityCounts(_ row:JSON)->(input:Int,output:Int,hit:Int?)? {
        func count(_ key:String,optional:Bool=false)->Int? {
            guard let raw=row[key],!(raw is NSNull) else {return optional ? 0:nil}
            guard let value=raw as? NSNumber,CFGetTypeID(value) != CFBooleanGetTypeID(),
                  let n=value as? Int,(0...1_000_000_000).contains(n) else {return nil}
            return n
        }
        guard let input=count("input_tokens"),let output=count("output_tokens"),let hit=count("cache_read_tokens",optional:true),
              input+output+hit>0 else {return nil}
        return (input+hit,output,row["cache_read_tokens"] is NSNumber ? hit:nil)
    }
    static func +(lhs:Self,rhs:Self)->Self {
        Self(input:lhs.input+rhs.input,output:lhs.output+rhs.output)
    }
}

struct TokenSeries {
    let dates:[Date]
    let unit:Calendar.Component
    var values:[Int]
    var totals:[Agent:Int]
    var profile:AccountTokens?
    var shown:Int
    var providers=[ProviderID:ProviderBucket]()
    var cache=CacheSample()
    var estimated=false
    var dailyOnly=0
    var localCodexCache=false
    var nativeInput:Int?,nativeOutput:Int?
    // A blank heat cell has no report. A measured zero is still a reading.
    var reported=[Bool]()
    func count(_ agent:Agent?)->Int? {
        if let agent {return totals[agent]}
        return totals.isEmpty && providers.isEmpty ? nil : totals.values.reduce(0,+)+providers.values.reduce(0){$0+$1.tokens}
    }
}

// Save percentage changes, never the chat text. A single percentage point
// can cover several replies. Distribute it once, preserving the integer sum.
struct ChatTotals:Codable,Equatable {
    var hours=[Int:Int]()
    var turns=[Date:Int]()
}

struct GeminiLedger:Codable {
    private struct Change:Codable {
        let at:Date, points:Int, starts:[Date]
        var basis:GeminiBasis?
    }
    private var reset:Date?
    private var changes=[Change]()
    private var history=ChatTotals()
    private var used:Int {changes.reduce(0){$0+$1.points}}
    var last:Date? {changes.last?.at}

    mutating func record(_ quota:Quota?,finished:[ResultEvent],running:[Job]=[])->Bool {
        guard let q=quota,let week=q.second,week.minutes==10080,(0...100).contains(week.left),
              week.reset>q.date,week.reset.timeIntervalSince(q.date)<=170*3600 else {return false}
        guard let basis=GeminiBasis.confirmed(q.plan) else {return false}
        let points=100-week.left
        if let reset,abs(week.reset.timeIntervalSince(reset))>=180 {
            // Ignore an older response or another account with an overlapping window.
            guard week.reset>reset,q.date>=reset.addingTimeInterval(-180) else {return false}
            history=totals()
            if history.turns.count>64 {
                for key in history.turns.keys.sorted().dropLast(64) {history.turns[key]=nil}
            }
            changes.removeAll(keepingCapacity:true)
            self.reset=week.reset
            if points==0 {return true}
        }
        // Upgrade a v2.0.3 ledger only after the same weekly window reports
        // a real tier. Never adopt the legacy manual preference.
        var migrated=false
        for i in changes.indices where changes[i].basis==nil {
            changes[i].basis=basis
            migrated=true
        }
        let earliest=week.reset.addingTimeInterval(-7*86400-180)
        let since=last ?? earliest
        let delta=points-used
        guard points>0,delta>=0,q.date>since,q.date>=earliest else {return migrated}
        var times=Set<Date>()
        func include(_ job:Job) {
            if job.agent == .gemini && !job.isGravity && (earliest...q.date).contains(job.start) {
                times.insert(job.start)
            }
        }
        for e in finished where e.at>since && e.at<=q.date && e.end != .fail && e.end != .stop {include(e.job)}
        if delta>0 {
            running.forEach(include)
            changes.append(Change(at:q.date,points:delta,starts:times.sorted(),basis:basis))
        } else {
            // Percentages are whole numbers. A new reply can share the latest
            // increment, but a refresh alone must not change any attribution.
            guard !times.isEmpty,let previous=changes.last,previous.basis==basis else {return migrated}
            times.formUnion(previous.starts)
            guard times.count>previous.starts.count else {return migrated}
            changes[changes.count-1]=Change(at:q.date,points:previous.points,starts:times.sorted(),basis:basis)
        }
        reset=week.reset
        return true
    }

    func totals(calendar:Calendar = .current)->ChatTotals {
        var out=history
        func add(_ n:Int,_ date:Date) {
            if let hour=calendar.dateInterval(of:.hour,for:date)?.start {
                out.hours[Int(hour.timeIntervalSince1970),default:0]+=n
            }
        }
        for item in changes {
            guard let basis=item.basis else {continue}
            let n=basis.tokens(item.points),count=item.starts.count
            if count==0 {add(n,item.at);continue}
            for (i,start) in item.starts.enumerated() {
                let share=n/count+(i<n%count ? 1:0)
                out.turns[start,default:0]+=share
                add(share,start)
            }
        }
        return out
    }
}

struct TokenBook:Equatable {
    var hours=[Agent:[Int:Int]]()
    var apiHours=[Agent:[Int:APITally]]()
    var splits=[Agent:[Int:NativeSplit]]()
    var turns=[String:Int]()
    var taskFiles=[String:URL]()
    var incomplete=false
    var account:AccountTokens?
    var caches=[Agent:[Int:CacheSample]]()
    var gravityHours=[Int:Int]()
    var gravitySteps=0
    var gravityTokens:Int {gravityHours.values.reduce(0,+)}
    var gravityHistory=[ResultEvent]()
    var chat=ChatTotals()
    var claudeChat=ChatTotals()
    var codeTimes=[Date:Int]()
    var deepCalls=[ProviderEvent]()
    var deepHours=[Int:ProviderBucket]()
    var codeHistory=[ResultEvent]()
    var indexedHistory:[ResultEvent] {gravityHistory+codeHistory}

    // Called after cross-file message deduplication. Revisions and forks
    // must not generate a second amount, even after archival.
    fileprivate mutating func recordCode(_ call:ClaudeCall,at time:Int,recent:Date) {
        if let output=call.deepOutput {
            let event=ProviderEvent(id:ProviderEvent.deepID(call.id),date:call.at,total:call.amount,
                input:call.amount-output,output:output,hit:call.cache?.hit,miss:call.cache?.miss,model:call.apiModel)
            deepCalls.append(event)
            deepHours[time,default:ProviderBucket()].add(event)
        } else {
            hours[.claude,default:[:]][time,default:0]+=call.amount
            if let model=call.apiModel {
                apiHours[.claude,default:[:]][time,default:APITally()].add(model:model,tokens:call.amount)
            }
            if let split=call.split {
                splits[.claude,default:[:]][time]=(splits[.claude]?[time] ?? NativeSplit())+split
            }
            if let sample=call.cache {
                caches[.claude,default:[:]][time]=(caches[.claude]?[time] ?? CacheSample())+sample
            }
            if call.at>=recent {codeTimes[call.at,default:0]+=call.amount}
        }
    }

    // Reuse the local calendar buckets, including 23/25-hour days. The
    // combined chart already contains this usage and must not add it again.
    func gravityToday(_ day:TokenSeries)->Int? {
        guard day.unit == .hour,!gravityHours.isEmpty else {return nil}
        return day.dates.reduce(0){$0+(gravityHours[Int($1.timeIntervalSince1970)] ?? 0)}
    }

    func tokens(for job:Job)->Int? {
        if job.agent == .gemini && !job.isGravity {return chat.turns[job.start] ?? turns[job.id]}
        if job.agent == .claude && !job.isClaudeCode {return claudeChat.turns[job.start] ?? turns[job.id]}
        return turns[job.id]
    }

    func series(_ span:TokenSpan,agent:Agent?=nil,now:Date=Date(),calendar c:Calendar = .current,providers:ProviderHistory=[:],selected:ProviderID?=nil,deepAPI:Bool=false,available:Set<Agent>?=nil,daily:Bool=false)->TokenSeries {
        let today=c.startOfDay(for:now), tomorrow=c.date(byAdding:.day,value:1,to:today)!
        // Each period uses one Codex source. A profile may already include
        // today's local activity, so never add session totals to the profile.
        var sources=hours
        if !deepAPI {
            for (time,b) in deepHours {sources[.claude,default:[:]][time,default:0]+=b.tokens}
        }
        if !chat.hours.isEmpty {sources[.gemini,default:[:]].merge(chat.hours,uniquingKeysWith:+)}
        if !claudeChat.hours.isEmpty {sources[.claude,default:[:]].merge(claudeChat.hours,uniquingKeysWith:+)}
        if let available {sources=sources.filter{available.contains($0.key)}}
        let profile=available?.contains(.openAI)==false || span == .today || (span != .all && account?.latest==nil) ? nil:account
        if let profile {sources[.openAI]=profile.days}
        let start:Date, unit:Calendar.Component
        switch span {
        case .today:start=today;unit = .hour
        case .week:start=c.date(byAdding:.day,value:-6,to:today)!;unit = .day
        case .month:start=c.date(byAdding:.month,value:-1,to:tomorrow)!;unit = .day
        case .year:start=c.date(byAdding:.year,value:-1,to:tomorrow)!;unit=daily ? .day:.month
        case .all:
            let builtIn=sources.compactMap{a,rows in selected==nil && (agent == nil || agent==a) ? rows.keys.min():nil}
            let extra=providers.compactMap{id,rows in agent==nil && (selected==nil || selected==id) ? rows.keys.min():nil}
            let earliest=(builtIn+extra).min()
            start=earliest.map{min(today,c.startOfDay(for:Date(timeIntervalSince1970:Double($0))))} ?? today
            unit=(c.dateComponents([.day],from:start,to:today).day ?? 0)<(daily ? 366:45) ? .day:.month
        }
        var dates=[Date]()
        var d=c.dateInterval(of:unit,for:start)!.start
        while d<tomorrow {
            dates.append(d)
            let next=c.date(byAdding:unit,value:1,to:d)!
            d=unit == .day ? c.startOfDay(for:next):next
        }
        // Resolve a timestamp against the actual local boundaries once
        // built. No per-event calendar conversion, even across a DST change.
        let boundaries=dates.map{Int($0.timeIntervalSince1970)}
        func bin(_ time:Int)->Int? {
            var lo=0,hi=boundaries.count
            while lo<hi {
                let mid=(lo+hi)/2
                if boundaries[mid]<=time {lo=mid+1} else {hi=mid}
            }
            return lo>0 ? lo-1:nil
        }
        let includesCodex=selected==nil && (agent==nil || agent == .openAI)
        var series=TokenSeries(dates:dates,unit:unit,values:Array(repeating:0,count:dates.count),totals:[:],
                               profile:includesCodex ? profile:nil,shown:dates.count)
        if daily {series.reported=Array(repeating:false,count:dates.count)}
        // The selected agent can have a much shorter history than the rest.
        // Its first chart point must not cut off the other sidebar totals.
        let first=span == .all ? Int.min:Int(start.timeIntervalSince1970)
        let last=Int(tomorrow.timeIntervalSince1970)
        // Account buckets do not include cache counters. Report measured
        // local input only on days covered by the selected account range.
        if includesCodex,let profile,let samples=caches[.openAI] {
            for (time,sample) in samples where time>=first && time<last {
                let day=unit == .day ? bin(time).map{boundaries[$0]} : Int(c.startOfDay(for:Date(timeIntervalSince1970:Double(time))).timeIntervalSince1970)
                guard let day,(profile.days[day] ?? 0)>0 else {continue}
                series.localCodexCache=true
                series.cache=series.cache+sample
            }
        }
        var split=NativeSplit()
        var latest=Int.min
        for (a,rows) in sources where !rows.isEmpty {
            var sum:Int?
            for (time,n) in rows where time>=first && time<last {
                sum=(sum ?? 0)+n
                guard selected==nil,agent == nil || agent==a else {continue}
                if let cache=caches[a]?[time],a != .openAI || profile==nil {series.cache=series.cache+cache}
                if agent==a,series.profile==nil,let measured=splits[a]?[time] {split=split+measured}
                if a == .claude,!deepAPI,let b=deepHours[time] {
                    series.cache=series.cache+b.cache
                    if agent==a {split=split+NativeSplit(input:b.input,output:b.output)}
                }
                if (a == .gemini && chat.hours[time] != nil) || (a == .claude && claudeChat.hours[time] != nil) {series.estimated=true}
                latest=max(latest,time)
                if let i=bin(time) {
                    series.values[i]+=n
                    if daily {series.reported[i]=true}
                }
            }
            series.totals[a]=sum
        }
        for (id,rows) in providers {
            for (time,b) in rows where time>=first && time<last {
                series.providers[id]=(series.providers[id] ?? ProviderBucket())+b
                guard agent==nil,selected==nil || selected==id else {continue}
                series.cache=series.cache+b.cache
                latest=max(latest,time)
                let unplotted=unit == .hour ? b.dailyTokens:0
                series.dailyOnly+=unplotted
                if let i=bin(time) {
                    series.values[i]+=b.tokens-unplotted
                    if daily && (unplotted==0 || b.tokens != unplotted) {series.reported[i]=true}
                }
            }
        }
        if span == .all,let total=profile?.lifetime {series.totals[.openAI]=total}
        if let agent,selected==nil,series.profile==nil,!series.estimated,
           let n=series.totals[agent],n>0,n==split.input+split.output {
            series.nativeInput=split.input
            series.nativeOutput=split.output
        }
        if span == .today {
            series.shown=dates.prefix(while:{$0<=now}).count
        } else if series.profile != nil {
            // Do not draw a plunge to zero for dates not yet reported.
            series.shown=dates.prefix(while:{$0.timeIntervalSince1970<=Double(latest)}).count
        }
        return series
    }
}

func million(_ count:Int?)->String {
    guard let count else {return "—"}
    if count==0 {return "0M"}
    if count<1000 {return "<0.001M"}
    return String(format:count>=100000 ? "%.2fM":"%.3fM",Double(count)/1e6)
}

// Each file keeps hour buckets, opaque turn IDs and one continuation cursor.
// No paths, prompts, model output, or conversation names in the cache.
private func tokenNumber(_ raw:Any?)->Int? {
    guard let x=raw as? NSNumber,CFGetTypeID(x) != CFBooleanGetTypeID(),
          let n=x as? Int,(0...1_000_000_000_000).contains(n) else {return nil}
    return n
}

struct CodexUsage {
    let total:Int,split:NativeSplit?,cache:CacheSample?

    // Both the on-demand facts and the incremental meter price the same
    // request. A larger cumulative jump might include other models.
    static func rateModel(_ payload:JSON,amount:Int,turnModel:String?,lastTotal:Int?=nil)->String? {
        let info=payload["info"] as? JSON
        let last=info?["last_token_usage"] as? JSON
        if let total=lastTotal ?? CodexUsage(last)?.total,total != amount {return nil}
        if payload["model"]==nil && info?["model"]==nil && last?["model"]==nil {
            guard let turnModel,!turnModel.isEmpty,turnModel.utf8.count<=200 else {return nil}
            return turnModel
        }
        let names=[payload["model"] as? String,info?["model"] as? String,last?["model"] as? String,turnModel]
        var first:String?,key:String?
        for case let name? in names where !name.isEmpty && name.utf8.count<=200 {
            let id=APIRates.canonical(name) ?? name.lowercased()
            if let key,key != id {return nil}
            if first==nil {first=name;key=id}
        }
        return first
    }

    init?(_ raw:Any?) {
        guard let data=raw as? JSON else {return nil}
        let input=tokenNumber(data["input_tokens"]),output=tokenNumber(data["output_tokens"])
        let calculated=input.flatMap{n in output.map{n+$0}}
        guard let sum=data["total_tokens"]==nil ? calculated:tokenNumber(data["total_tokens"]) else {return nil}
        total=sum
        // Both cached input and reasoning output are already included.
        split=calculated==sum ? NativeSplit(input:input ?? 0,output:output ?? 0):nil
        let hit=tokenNumber(data["cached_input_tokens"] ?? data["cache_read_input_tokens"])
        cache=CacheSample.measured(hit,input)
    }
}

// A child uses its own turn_id for model selection, even when its tokens
// belong to a parent's ledger turn. Keep upcoming IDs in memory only.
private struct CodexAPIContext:Codable {
    private var session:String?,active:String?
    private var started=false
    private var id:String?,nextID:String?,nextModel:String?
    private enum CodingKeys:String,CodingKey {case session,active,started}

    mutating func model(_ type:String,_ payload:JSON,row:JSON,ledgerTurn:String?)->String? {
        let key=(payload["turn_id"] as? String).flatMap{!$0.isEmpty && $0.utf8.count<=256 ? $0:nil}
        if started && id==nil {id=ledgerTurn}
        if type=="token_count" {
            if let key,key != id {return key==nextID ? nextModel:nil}
            return active
        }
        let explicit=((payload["model"] ?? row["model"]) as? String).flatMap{!$0.isEmpty && $0.utf8.count<=200 ? $0:nil}
        let model=APIRates.canonical(explicit)
        switch type {
        case "session_meta":
            self=Self()
            session=model
            active=model
        case "turn_context":
            if started,let key,key != id {
                if key != nextID {nextID=key;nextModel=session}
                if explicit != nil {nextModel=model}
            } else {
                if let key,key != id {id=key;active=session}
                if explicit != nil {active=model}
            }
        case "task_started":
            if let key,key==nextID {active=nextModel}
            else if key==nil || key != id {active=session}
            if explicit != nil {active=model}
            id=key;started=true;nextID=nil;nextModel=nil
        case "task_complete","turn_aborted":
            if key==nil || key==id {started=false;id=nil;active=session}
            if key==nextID {nextID=nil;nextModel=nil}
        default:break
        }
        return nil
    }
}

struct MeterFile:Codable {
    var size:UInt64=0, offset:UInt64=0
    var stamp=Date.distantPast
    var turn:String?
    var previous:Int?
    var previousSplit:NativeSplit?
    var previousCache:CacheSample?
    var lastOnlyAt:Date?
    var cache=[Int:CacheSample]()
    var splits=[Int:NativeSplit]()
    struct GravityTurn:Codable {
        let index:Int,start:Date
        var end:Date,amount:Int,failed:Bool
    }
    var gravityTurns:[GravityTurn]?
    var codeCalls:[ClaudeCall]?
    var codeStart:Date?
    var gravitySteps:Int?
    var sessionKey:String?
    var agentRaw:String?
    var hours=[Int:Int](), turns=[String:Int]()
    var apiVersion:String?
    var apiHours:[Int:APITally]?
    private var apiContext:CodexAPIContext?

    fileprivate mutating func enablePricing(for agent:Agent) {
        apiVersion=APIRates.version
        if agent == .openAI && apiContext==nil {apiContext=CodexAPIContext()}
    }

    @discardableResult mutating func record(_ n:Int,_ timestamp:Any?,cache sample:CacheSample?=nil,split:NativeSplit?=nil,only:String?=nil,model:String?=nil)->Date? {
        guard n>0,n<1_000_000_000_000,
              let date=unix(timestamp),date.timeIntervalSince1970>0,
              date.timeIntervalSinceNow<300,
              let hour=Calendar.current.dateInterval(of:.hour,for:date)?.start else {return nil}
        if let only,turn != only {return date}
        let t=Int(hour.timeIntervalSince1970)
        if let sample,sample.hit+sample.miss<=n {cache[t]=(cache[t] ?? CacheSample())+sample}
        if let split,split.input+split.output==n {splits[t]=(splits[t] ?? NativeSplit())+split}
        hours[t,default:0]+=n
        if let model {
            if apiHours==nil {apiHours=[:]}
            apiHours?[t,default:APITally()].add(model:model,tokens:n)
        }
        if let turn {turns[turn,default:0]+=n}
        if let count=gravitySteps {gravitySteps=count+1}
        return date
    }

    mutating func codex(_ data:Data,only:String?=nil,
                        observed:(Date,Int,NativeSplit?,CacheSample?)->Void={_,_,_,_ in}) {
        guard data.count<16384 || apiContext != nil,let obj=dict(data),let kind=obj["type"] as? String,
              let p=obj["payload"] as? JSON else {return}
        let event=kind=="event_msg" ? (p["type"] as? String ?? ""):kind
        let model=apiContext?.model(event,p,row:obj,ledgerTurn:turn)
        guard kind=="event_msg",data.count<16384 else {return}
        switch p["type"] as? String {
        case "task_started":
            turn=(p["root_turn_id"] as? String) ?? (p["turn_id"] as? String)
        case "token_count":
            guard let info=p["info"] as? JSON else {return}
            let pricing=apiContext != nil,last=CodexUsage(info["last_token_usage"])
            func rateModel(_ n:Int)->String? {
                pricing ? CodexUsage.rateModel(p,amount:n,turnModel:model,lastTotal:last?.total):nil
            }
            guard let cumulative=CodexUsage(info["total_token_usage"]) else {
                // Some clients publish the last request before the running
                // counter catches up. Advance that baseline exactly once.
                guard info["total_token_usage"]==nil || info["total_token_usage"] is NSNull,
                      let last,let date=unix(obj["timestamp"]),date != lastOnlyAt,
                      let recorded=record(last.total,obj["timestamp"],cache:last.cache,split:last.split,only:only,model:rateModel(last.total)) else {return}
                if only==nil || only==turn {observed(recorded,last.total,last.split,last.cache)}
                lastOnlyAt=date
                if previous==nil {
                    previousSplit=last.split
                    previousCache=last.cache
                } else {
                    previousSplit=previousSplit.flatMap{prior in last.split.map{prior+$0}}
                    previousCache=previousCache.flatMap{prior in last.cache.map{prior+$0}}
                }
                previous=(previous ?? 0)+last.total
                return
            }
            let total=cumulative.total
            defer {previous=total;previousSplit=cumulative.split;previousCache=cumulative.cache}
            guard total != previous else {return}
            // A resumed file may begin with millions of inherited tokens.
            let amount:Int
            if let prior=previous,total>prior {amount=total-prior}
            else {amount=last?.total ?? (previous == nil ? total:0)}
            let request=amount==last?.total ? last:nil
            var delta:NativeSplit?,deltaCache:CacheSample?
            if previous==nil,amount==total {
                delta=cumulative.split
                deltaCache=cumulative.cache
            } else if let prior=previous,total>prior,let a=previousSplit,let b=cumulative.split,
                      b.input>=a.input,b.output>=a.output {
                delta=NativeSplit(input:b.input-a.input,output:b.output-a.output)
                if let before=previousCache,let after=cumulative.cache {
                    deltaCache=CacheSample.measured(after.hit-before.hit,b.input-a.input)
                }
            }
            // Ledger buckets can aggregate several requests. Expose a split
            // for per-call pricing only when the last request agrees with
            // the increment and any independently measured components.
            let split=request?.split ?? delta
            let sample=request?.cache ?? deltaCache
            if let date=record(amount,obj["timestamp"],cache:sample,split:split,only:only,model:rateModel(amount)),only==nil || only==turn {
                let agrees=request != nil && (delta==nil || delta==split) && (deltaCache==nil || deltaCache==sample)
                observed(date,amount,agrees ? split:nil,sample)
            }
        default:break
        }
    }
}

// Bounded line reader. A partial write is retried from its line start on the next change.
@discardableResult func lines(_ handle:FileHandle,from offset:UInt64=0,limit:Int,
                              cancelled:()->Bool={false},_ consume:(Data)->Void) throws -> UInt64 {
    var cursor=offset, complete=offset, partial=Data(), skip=false
    if offset>0 {try handle.seek(toOffset:offset)}
    // FileHandle may return autoreleased NSData. Drain it after each read,
    // including the read itself, even during a multi-gigabyte cold scan.
    while !cancelled(),let chunk=try autoreleasepool(invoking:{ try handle.read(upToCount:131072) }),!chunk.isEmpty {
        autoreleasepool {
            var lo=0
            while lo<chunk.count {
                let end=chunk[lo...].firstIndex(of:10) ?? chunk.count
                if end-lo+partial.count>limit {skip=true}
                if !skip {partial.append(chunk[lo..<end])}
                if end<chunk.count {
                    if !skip && !partial.isEmpty {consume(partial)}
                    partial.removeAll(keepingCapacity:true)
                    skip=false
                    complete=cursor+UInt64(end+1)
                }
                lo=end+1
            }
        }
        cursor+=UInt64(chunk.count)
    }
    return complete
}

// Aggregated counters retained locally after a client prunes or deletes old
// session files. Stores only opaque session keys, timestamps and counts.
struct ArchivedSession:Codable,Equatable {
    let agent:String
    var hours:[Int:Int]
    var splits:[Int:NativeSplit]
    var cache:[Int:CacheSample]
    var gravitySteps:Int?
    var codeCalls:[ClaudeCall]?
    var archivedAt:Date
    var apiVersion:String?
    var apiHours:[Int:APITally]?
    var totalTokens:Int {
        if let calls=codeCalls {return calls.reduce(0){$0+$1.amount}}
        return hours.values.reduce(0,+)
    }
}

final class TokenIndex {
    private(set) var revision:UInt64=0
    struct Source {
        let file:URL,agent:Agent,key:String,sessionKey:String
        let size:UInt64,stamp:Date
    }
    private let root:URL, cache:URL?, archive:URL?, helper:URL?
    private var meters=[String:MeterFile]()
    private var archivedSessions=[String:ArchivedSession]()
    private var sources=[Source]()
    // Called on the index queue. Swift's value snapshots let a separate reader
    // inspect only these files without another directory walk or shared cursor.
    func projectionSnapshot()->([Source],[String:MeterFile]) {(sources,meters)}
    private var active=[Int]()
    private var zone=TimeZone.current.identifier
    private var lastSave=Date.distantPast
    private var loaded=false
    private var archiveLoaded=false
    private var last=TokenBook()
    private(set) var scanned=0
    static var defaultArchiveURL:URL? {
        fm.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?
            .appendingPathComponent("Agent Island/token-archive-v1.plist")
    }
    init(root:URL=URL(fileURLWithPath:home),
         cache:URL?=fm.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("local.clearlove.AgentIsland/tokens-v3.plist"),
         archive:URL?=nil,
         helper:URL?=Bundle.main.url(forResource:"Archive",withExtension:"cjs")) {
        self.root=root;self.cache=cache;self.archive=archive;self.helper=helper
    }
    // Desktop Code and Cowork retain isolated CLI homes. Only return their
    // transcript lanes; do not visit browser storage, mounts or worktrees.
    static func claudeDesktopFolders(_ root:URL)->[URL] {
        var folders=[URL]()
        let support=root.appendingPathComponent("Library/Application Support/Claude")
        let skip:Set<String>=[".git","node_modules","vendor","worktrees","mounts","artifacts","attachments","workspace","snapshots"]
        for folder in ["local-agent-mode-sessions","claude-code-sessions"] {
            let base=support.appendingPathComponent(folder)
            guard base.resolvingSymlinksInPath().path==base.path,
                  let walk=fm.enumerator(at:base,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],options:[.skipsPackageDescendants]) else {continue}
            for case let dir as URL in walk where dir.hasDirectoryPath {
                let name=dir.lastPathComponent
                guard walk.level<=8,!skip.contains(name),
                      (try? dir.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false
                else {walk.skipDescendants();continue}
                if name==".claude" {
                    walk.skipDescendants()
                    for lane in ["projects","transcripts"] {
                        let url=dir.appendingPathComponent(lane)
                        if (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true,
                           url.resolvingSymlinksInPath().path==url.path {folders.append(url)}
                    }
                }
            }
        }
        return folders
    }

    static func geminiFile(_ file:URL)->Bool {
        guard ["json","jsonl"].contains(file.pathExtension),
              file.deletingLastPathComponent().lastPathComponent=="chats" else {return false}
        let stem=file.deletingPathExtension().lastPathComponent
        return stem.hasPrefix("session-") || UUID(uuidString:stem) != nil
    }
    private func inventory()->[Source] {
        var result=[Source](),seen=Set<String>(),rollouts=[String:Int](),chats=[String:Int]()
        let primary:[(Agent,String)]=[(.openAI,".codex/sessions"),(.openAI,".codex/archived_sessions"),
                                     (.claude,".claude/projects"),(.claude,".claude/transcripts"),(.gemini,".gemini/tmp")]
        let locations=primary.map{($0.0,root.appendingPathComponent($0.1))}+Self.claudeDesktopFolders(root).map{(Agent.claude,$0)}
        for (a,base) in locations {
            guard base.resolvingSymlinksInPath().path==base.path,
                  let list=fm.enumerator(at:base,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles]) else {continue}
            for case let file as URL in list {
                if a == .gemini && file.hasDirectoryPath && list.level==2 &&
                    file.lastPathComponent != "chats" {list.skipDescendants();continue}
                let name=file.lastPathComponent
                switch a {
                case .openAI:
                    guard name.hasPrefix("rollout-"),name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst") else {continue}
                case .claude:guard name.hasSuffix(".jsonl") else {continue}
                case .gemini:guard Self.geminiFile(file) else {continue}
                case .antigravity:continue
                }
                guard let src=source(file,a),seen.insert(src.key).inserted else {continue}
                if a == .gemini {
                    let base=file.deletingPathExtension()
                    let id=base.lastPathComponent
                    let bare=id.hasPrefix("session-") ? String(id.dropFirst(8)):id
                    let key=UUID(uuidString:bare)?.uuidString ?? base.path
                    if let pos=chats[key] {
                        let old=result[pos]
                        if src.size>0 && (old.size==0 || src.stamp>old.stamp ||
                           (src.stamp==old.stamp && src.size>old.size)) {result[pos]=src}
                        continue
                    }
                    chats[key]=result.count
                } else if a == .openAI {
                    let compressed=file.pathExtension=="zst"
                    let stem=compressed ? String(name.dropLast(4)):name
                    if let pos=rollouts[stem] {
                        let prior=result[pos]
                        if src.size>0 && (prior.size==0 || (!compressed && prior.file.pathExtension=="zst")) {result[pos]=src}
                        continue
                    }
                    rollouts[stem]=result.count
                }
                result.append(src)
            }
        }
        // The two transcripts and their chunks contain the same model calls.
        // Select one stream per conversation across Antigravity and Antigravity IDE.
        var conversations=Set<String>()
        for folder in [".gemini/antigravity/brain",".gemini/antigravity-ide/brain"] {
            let brain=root.appendingPathComponent(folder)
            if let dirs=try? fm.contentsOfDirectory(at:brain,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) {
                for dir in dirs where UUID(uuidString:dir.lastPathComponent) != nil {
                    let logs=dir.appendingPathComponent(".system_generated/logs")
                    guard logs.resolvingSymlinksInPath().path==logs.path else {continue}
                    for name in ["transcript.jsonl","transcript_full.jsonl"] {
                        guard let src=source(logs.appendingPathComponent(name),.antigravity),src.size>0 else {continue}
                        if conversations.insert(src.sessionKey).inserted,seen.insert(src.key).inserted {result.append(src)}
                        break
                    }
                }
            }
        }
        return result
    }
    private static func logicalKey(for u:URL,_ a:Agent)->String {
        let name=u.lastPathComponent
        switch a {
        case .openAI:
            let stem=u.pathExtension=="zst" ? String(name.dropLast(4)):name
            return "codex:"+stem
        case .antigravity:
            let conv=u.pathComponents.dropLast(3).last ?? name
            return "ag:"+conv.lowercased()
        case .gemini:
            let base=u.deletingPathExtension().lastPathComponent
            let bare=base.hasPrefix("session-") ? String(base.dropFirst(8)):base
            if let id=UUID(uuidString:bare)?.uuidString {return "gem:"+id}
            let hash=Data(SHA256.hash(data:Data((u.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent+"/"+base).utf8)).prefix(12)).base64EncodedString()
            return "gem:"+hash
        case .claude:
            let stem=u.deletingPathExtension().lastPathComponent
            if UUID(uuidString:stem) != nil {return "cc:"+stem}
            let parent=u.deletingLastPathComponent().lastPathComponent
            let hash=Data(SHA256.hash(data:Data((parent+"/"+stem).utf8)).prefix(12)).base64EncodedString()
            return "cc:"+hash
        }
    }
    // Older indexes used the original spelling of a conversation UUID.
    // Normalize only this ledger key. Task IDs and file paths stay intact.
    private static func archiveKey(_ key:String)->String {
        key.hasPrefix("ag:") ? key.lowercased():key
    }
    private func source(_ u:URL,_ a:Agent)->Source? {
        guard let attr=try? fm.attributesOfItem(atPath:u.path),attr[.type] as? FileAttributeType == .typeRegular,
              let bytes=attr[.size] as? UInt64,let stamp=attr[.modificationDate] as? Date,
              let ino=attr[.systemFileNumber] as? UInt64,let born=attr[.creationDate] as? Date else {return nil}
        return Source(file:u,agent:a,key:"\(a.rawValue)-\(ino)-\(born.timeIntervalSince1970)",
                      sessionKey:Self.logicalKey(for:u,a),size:bytes,stamp:stamp)
    }
    // Only the utility queue calls this. Compact idle mode never walks session folders.
    // Resolve only the requested turn on the index queue. These are the
    // same physical files used for the ledger, including child sessions.
    func taskSources(_ id:String)->[(URL,Int)] {
        var result=[(URL,Int)]()
        for source in sources where source.agent == .openAI {
            if let amount=meters[source.key]?.turns[id],amount>0 {
                result.append((source.file,amount))
            }
        }
        return result
    }
    func read(full:Bool=true)->TokenBook {
        let tz=TimeZone.current.identifier
        let cold = !loaded || zone != tz
        if !archiveLoaded {
            if let archive,let data=try? Data(contentsOf:archive,options:.mappedIfSafe),
               let saved=try? PropertyListDecoder().decode([String:ArchivedSession].self,from:data) {
                for (key,row) in saved {
                    let logical=Self.archiveKey(key)
                    if let prior=archivedSessions[logical],prior.totalTokens>row.totalTokens ||
                        (prior.totalTokens==row.totalTokens && prior.archivedAt>=row.archivedAt) {continue}
                    archivedSessions[logical]=row
                }
            }
            archiveLoaded=true
        }
        if cold {
            meters.removeAll()
            if let cache,let data=try? Data(contentsOf:cache,options:.mappedIfSafe),
               let records=try? PropertyListDecoder().decode([String:MeterFile].self,from:data),
               records["tz:"+tz] != nil {meters=records;meters.removeValue(forKey:"tz:"+tz)}
            zone=tz;loaded=true;sources=[]
        }
        // A foreground tick only checks recently written, uncompressed files.
        // Discover new sessions on open, job changes and the minute refresh.
        var discover=full || cold
        var updates=[Int]()
        if !discover {
            for i in active {
                let f=sources[i]
                guard let next=source(f.file,f.agent),next.key==f.key else {discover=true;break}
                if next.size != f.size || next.stamp != f.stamp {
                    sources[i]=next
                    updates.append(i)
                }
            }
            if !discover && updates.isEmpty {return last}
        }
        var archived=[Source](),failed = !discover && last.incomplete,changed=false,archiveDirty=false
        if discover {
            sources=inventory()
            active=sources.indices.filter{ -sources[$0].stamp.timeIntervalSinceNow<86400 && sources[$0].file.pathExtension != "zst" }
            let keys=Set(sources.map(\.key))
            let liveSessionKeys=Set(sources.map(\.sessionKey))
            let before=meters.count
            for key in meters.keys.filter({!keys.contains($0)}) {
                guard let old=meters.removeValue(forKey:key) else {continue}
                guard archive != nil else {continue}
                let logical=Self.archiveKey(old.sessionKey ?? key)
                guard !liveSessionKeys.contains(logical) else {continue}
                let hasData = !old.hours.isEmpty || (old.codeCalls?.isEmpty == false)
                guard hasData else {continue}
                let inferredAgent=old.agentRaw ?? Agent.allCases.first{key.hasPrefix($0.rawValue+"-")}?.rawValue
                guard let agentRaw=inferredAgent else {continue}
                let candidate=ArchivedSession(agent:agentRaw,hours:old.hours,splits:old.splits,cache:old.cache,
                                              gravitySteps:old.gravitySteps,codeCalls:old.codeCalls,archivedAt:Date(),
                                              apiVersion:old.apiVersion,apiHours:old.apiHours)
                if let prior=archivedSessions[logical],prior.totalTokens>=candidate.totalTokens {continue}
                archivedSessions[logical]=candidate
                archiveDirty=true
            }
            changed=before != meters.count || archiveDirty
        }
        let work=discover ? sources:updates.map{sources[$0]}
        let calendar=Calendar.current
        let midnight=calendar.startOfDay(for:Date())
        let today=Int(midnight.timeIntervalSince1970)
        // Backfill only live sources with today's usage. A rate-table change
        // must not trigger a replay of the entire historical index.
        func needsPricing(_ m:MeterFile,_ f:Source)->Bool {
            guard m.apiVersion != APIRates.version,f.file.pathExtension != "zst" else {return false}
            return (m.codeCalls?.last?.at ?? .distantPast)>=midnight || m.hours.keys.contains{$0>=today}
        }
        for f in work {
            if let existing=meters[f.key],existing.size==f.size,existing.stamp==f.stamp,
               existing.gravitySteps==nil || existing.gravityTurns != nil,
               f.agent != .claude || existing.codeCalls != nil,!needsPricing(existing,f) {continue}
            scanned+=1
            changed=true
            if f.file.pathExtension=="zst" {archived.append(f);continue}
            do {
                var m=MeterFile()
                if let old=meters[f.key],old.size<f.size,old.apiVersion==APIRates.version,
                   f.agent == .openAI || (f.agent == .claude && old.codeCalls != nil) {m=old}
                m.enablePricing(for:f.agent)
                if f.agent == .openAI {
                    let input=try FileHandle(forReadingFrom:f.file)
                    defer {try? input.close()}
                    // Context records can carry large instructions. Retain
                    // only the canonical model and the old event size limit.
                    let at=try lines(input,from:m.offset,limit:1024*1024) { data in
                        if Self.meterLine(data) {m.codex(data)}
                    }
                    m.offset=at
                } else if f.agent == .antigravity {
                    try readGravity(f.file,&m)
                } else if f.agent == .claude {
                    var log=ClaudeLog(previous:m.codeCalls ?? [],start:m.codeStart)
                    let input=try FileHandle(forReadingFrom:f.file)
                    defer {try? input.close()}
                    m.offset=try lines(input,from:m.offset,limit:1024*1024){line in
                        if line.range(of:Self.usageKey) != nil || line.range(of:Self.inputKey) != nil,
                           let item=dict(line) {log.accept(item)}
                    }
                    m.codeCalls=log.calls
                    m.codeStart=log.start
                } else {try readGemini(f,&m)}
                m.size=f.size;m.stamp=f.stamp
                m.sessionKey=f.sessionKey;m.agentRaw=f.agent.rawValue
                meters[f.key]=m
                if archive != nil,archivedSessions.removeValue(forKey:f.sessionKey) != nil {archiveDirty=true}
            } catch {failed=true}
        }
        if !archived.isEmpty {failed = !unpack(archived) || failed}
        if archive != nil {
            for f in sources where meters[f.key] != nil {
                if archivedSessions.removeValue(forKey:f.sessionKey) != nil {
                    archiveDirty=true;changed=true
                }
            }
        }
        if !cold && !changed && !archiveDirty && failed==last.incomplete {return last}
        var book=TokenBook()
        book.incomplete=failed
        var seenCode=Set<String>()
        let recent=Date().addingTimeInterval(-8*86400)
        for f in sources {
            guard let m=meters[f.key] else {continue}
            if let calls=m.codeCalls {
                var tasks=[Date:(Date,Int,Bool)]()
                for call in calls where seenCode.insert(call.id).inserted {
                    guard let hour=calendar.dateInterval(of:.hour,for:call.at)?.start else {continue}
                    book.recordCode(call,at:Int(hour.timeIntervalSince1970),recent:recent)
                    let prior=tasks[call.start]
                    tasks[call.start]=(max(prior?.0 ?? call.at,call.at),(prior?.1 ?? 0)+call.amount,
                                       (prior?.2 ?? true) && call.observedStart)
                }
                for (start,(end,n,observed)) in tasks.sorted(by:{$0.value.0>$1.value.0}).prefix(32) {
                    let id="cc:\(f.key):\(start.timeIntervalSince1970)"
                    let job=Job(id:id,agent:.claude,title:"",start:start,uncertain:!observed)
                    book.codeHistory.append(ResultEvent(job:job,end:.done,at:end))
                    book.turns[id]=n
                    book.taskFiles[id]=f.file
                }
                continue
            }
            if let steps=m.gravitySteps {
                book.gravitySteps+=steps
                book.gravityHours.merge(m.hours,uniquingKeysWith:+)
                let conversation=f.file.pathComponents.dropLast(3).last ?? f.key
                for turn in m.gravityTurns ?? [] {
                    let id="ag:\(conversation):\(turn.index)"
                    let job=Job(id:id,agent:.antigravity,title:"",start:turn.start,uncertain:turn.index<0)
                    book.gravityHistory.append(ResultEvent(job:job,end:turn.failed ? .fail:.done,at:turn.end))
                    book.turns[id]=turn.amount
                    book.taskFiles[id]=f.file
                }
            }
            book.caches[f.agent,default:[:]].merge(m.cache,uniquingKeysWith:+)
            if m.apiVersion==APIRates.version,let prices=m.apiHours {
                book.apiHours[f.agent,default:[:]].merge(prices,uniquingKeysWith:+)
            }
            if !m.splits.isEmpty {book.splits[f.agent,default:[:]].merge(m.splits,uniquingKeysWith:+)}
            for (time,n) in m.hours {book.hours[f.agent,default:[:]][time,default:0]+=n}
            for (id,n) in m.turns {book.turns[id,default:0]+=n}
        }
        if archive != nil,!archivedSessions.isEmpty {
            let liveSessionKeys=Set(sources.map(\.sessionKey))
            for (logical,saved) in archivedSessions where !liveSessionKeys.contains(logical) {
                guard let agent=Agent(rawValue:saved.agent) else {continue}
                if let calls=saved.codeCalls {
                    for call in calls where seenCode.insert(call.id).inserted {
                        guard let hour=calendar.dateInterval(of:.hour,for:call.at)?.start else {continue}
                        book.recordCode(call,at:Int(hour.timeIntervalSince1970),recent:recent)
                    }
                    continue
                }
                if let steps=saved.gravitySteps {
                    book.gravitySteps+=steps
                    book.gravityHours.merge(saved.hours,uniquingKeysWith:+)
                }
                book.caches[agent,default:[:]].merge(saved.cache,uniquingKeysWith:+)
                if saved.apiVersion==APIRates.version,let prices=saved.apiHours {
                    book.apiHours[agent,default:[:]].merge(prices,uniquingKeysWith:+)
                }
                if !saved.splits.isEmpty {book.splits[agent,default:[:]].merge(saved.splits,uniquingKeysWith:+)}
                for (time,n) in saved.hours {book.hours[agent,default:[:]][time,default:0]+=n}
            }
        }
        book.codeHistory.sort{$0.at==$1.at ? $0.job.id<$1.job.id:$0.at>$1.at}
        for e in book.codeHistory.dropFirst(32) {book.turns.removeValue(forKey:e.job.id)}
        book.codeHistory=Array(book.codeHistory.prefix(32))
        book.gravityHistory.sort{$0.at==$1.at ? $0.job.id<$1.job.id:$0.at>$1.at}
        book.gravityHistory=Array(book.gravityHistory.prefix(32))
        let retained=Set(book.indexedHistory.map{$0.job.id})
        book.taskFiles=book.taskFiles.filter{retained.contains($0.key)}
        if archiveDirty,let archive {
            let encoder=PropertyListEncoder()
            encoder.outputFormat = .binary
            try? fm.createDirectory(at:archive.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try? encoder.encode(archivedSessions).write(to:archive,options:.atomic)
        }
        if changed && (!archived.isEmpty || -lastSave.timeIntervalSinceNow>30),let cache {
            let encoder=PropertyListEncoder()
            encoder.outputFormat = .binary
            var saved=meters
            saved["tz:"+zone]=MeterFile()
            try? fm.createDirectory(at:cache.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try? encoder.encode(saved).write(to:cache,options:.atomic)
            lastSave=Date()
        }
        revision &+= 1
        last=book
        return book
    }
    private static let event=Data(#""event_msg""#.utf8)
    private static let meterEvents=["token_count","task_started","task_complete","turn_aborted"].map{Data(("\""+$0+"\"").utf8)}
    private static let contexts=[Data(#""session_meta""#.utf8),Data(#""turn_context""#.utf8)]
    private static func meterLine(_ data:Data)->Bool {
        // Field order changes when clients rewrite JSONL. Inspect the tail
        // too without decoding every message, tool response or prompt.
        func marked(_ key:Data)->Bool {
            data.prefix(144).range(of:key) != nil || (data.count>144 && data.suffix(96).range(of:key) != nil)
        }
        if data.count<16384,marked(event) {return meterEvents.contains{data.range(of:$0) != nil}}
        return contexts.contains(where:marked)
    }

    private func unpack(_ files:[Source])->Bool {
        guard let helper else {return false}
        guard let node=["ChatGPT","Codex"].map({"/Applications/"+$0+".app/Contents/Resources/node"})
            .first(where:{fm.isExecutableFile(atPath:$0)}) else {return false}
        var done=0
        for first in stride(from:0,to:files.count,by:96) {
            let batch=Array(files[first...].prefix(96))
            let p=Process(), pipe=Pipe()
            p.executableURL=URL(fileURLWithPath:node)
            p.arguments=[helper.path]+batch.map{$0.file.path}
            p.environment=["PATH":"/usr/bin:/bin"]
            p.standardInput=FileHandle.nullDevice;p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
            p.qualityOfService = .utility
            do {
                try p.run()
                var m=MeterFile()
                try lines(pipe.fileHandleForReading,limit:16384) { data in
                    if data.first==123 {m.codex(data);return}
                    let line=String(decoding:data,as:UTF8.self)
                    if line.hasPrefix("file ") {m=MeterFile()}
                    if line.hasPrefix("ok "),let i=Int(line.dropFirst(3)),batch.indices.contains(i) {
                        let f=batch[i]
                        m.size=f.size;m.stamp=f.stamp
                        m.sessionKey=f.sessionKey;m.agentRaw=f.agent.rawValue
                        meters[f.key]=m
                        done+=1
                    }
                }
                p.waitUntilExit()
            } catch {if p.isRunning {p.terminate()};return false}
        }
        return done==files.count
    }

    private static let gravityKey=Data(#""input_tokens""#.utf8)
    private static let userKey=Data(#""USER_INPUT""#.utf8)
    private func readGravity(_ file:URL,_ m:inout MeterFile) throws {
        let input=try FileHandle(forReadingFrom:file)
        defer {try? input.close()}
        var steps=[Int:(String,Int,Bool,CacheSample?,NativeSplit,String?)](),starts=[Int:Date]()
        // Updated steps replace earlier snapshots. Keep no conversation content.
        try lines(input,limit:1024*1024) {line in
            guard line.range(of:Self.gravityKey) != nil || line.range(of:Self.userKey) != nil,
                  let row=dict(line),let index=row["step_index"] as? Int,index>=0,
                  let time=row["created_at"] as? String else {return}
            if row["type"] as? String=="USER_INPUT",let date=unix(time) {starts[index]=date;return}
            guard row["source"] as? String=="MODEL",row["type"] as? String=="PLANNER_RESPONSE",
                  let model=row["model"] as? String,!model.isEmpty else {return}
            guard let (input,out,hit)=NativeSplit.gravityCounts(row) else {return}
            steps[index]=(time,input+out,row["status"] as? String=="ERROR",CacheSample.measured(hit,input),
                          NativeSplit(input:input,output:out),APIRates.canonical(model))
        }
        // A user turn can span many model calls. System-only conversations
        // form one task. An edited step contributes only its last valid usage.
        m.gravitySteps=0
        var turns=[MeterFile.GravityTurn](),boundary = -1
        for i in Set(starts.keys).union(steps.keys).sorted() {
            if starts[i] != nil {boundary=i}
            guard let (time,n,failed,sample,split,model)=steps[i],let date=m.record(n,time,cache:sample,split:split,model:model) else {continue}
            if turns.last?.index != boundary {
                let start=min(starts[boundary] ?? date,date)
                turns.append(.init(index:boundary,start:start,end:date,amount:n,failed:failed))
            } else {
                let j=turns.count-1
                turns[j].amount+=n
                turns[j].end=max(turns[j].end,date)
                turns[j].failed=failed
            }
        }
        m.gravityTurns=Array(turns.suffix(32))
    }

    private static let usageKey=Data(#""usage""#.utf8)
    private static let inputKey=Data(#""user""#.utf8)
    struct GeminiSample {
        let at:Date,total:Int,cache:CacheSample?,split:NativeSplit?
        let apiModel:String?
        init?(_ data:JSON,at:Date,headless:Bool,model:String?=nil) {
            let usage=(data["tokens"] ?? data["usageMetadata"]) as? JSON ?? data
            var invalid=false
            func value(_ names:String...)->Int? {
                for name in names {
                    guard let raw=usage[name],!(raw is NSNull) else {continue}
                    guard let n=tokenNumber(raw) else {invalid=true;return nil}
                    return n
                }
                return nil
            }
            let prompt=value("prompt","promptTokenCount","input_tokens","prompt_tokens")
            let input=prompt ?? value("input")
            let output=value("candidates","output","output_tokens","completion_tokens","candidates_tokens","candidatesTokenCount")
            let thinking=value("thoughts","reasoning","thoughts_tokens","reasoning_tokens","thoughtsTokenCount") ?? 0
            let tool=value("tool","tool_tokens","toolUsePromptTokenCount") ?? 0
            let hit=value("cached","cached_tokens","cachedContentTokenCount")
            let stated=value("total","total_tokens","totalTokenCount")
            guard !invalid else {return nil}
            var measured:NativeSplit?,sample:CacheSample?
            if let input {
                let generated=(output ?? 0)+thinking
                let base=input+tool+generated
                // Older direct sessions and flat headless stats used net
                // input. Explicit totals settle the ambiguity when present.
                let net=stated.map{$0==base+(hit ?? 0)} ?? (prompt==nil && (!headless || data["tokens"]==nil))
                let inclusive=input+(net ? hit ?? 0:0)+tool
                if output != nil && (stated==nil || stated==inclusive+generated) {
                    measured=NativeSplit(input:inclusive,output:generated)
                }
                if measured != nil || output==nil && (stated ?? inclusive)>=inclusive {
                    sample=CacheSample.measured(hit,inclusive)
                }
            }
            guard let n=stated ?? measured.map({$0.input+$0.output}),n>0,n<1_000_000_000_000 else {return nil}
            self.at=at;total=n;cache=sample;split=measured
            apiModel=APIRates.canonical(model ?? data["model"] as? String)
        }
    }

    private func readGemini(_ f:Source,_ m:inout MeterFile) throws {
        var seen=[String:GeminiSample](),summary=[GeminiSample]()
        func accept(_ item:JSON) {
            let time=unix(item["timestamp"] ?? item["created_at"])
            if item["type"] as? String != "user",item["tokens"] != nil || item["usageMetadata"] != nil,
               let time,let sample=GeminiSample(item,at:time,headless:false) {
                let id=(item["id"] as? String).flatMap{!$0.isEmpty && $0.utf8.count<=256 ? $0:nil}
                seen[id ?? String(time.timeIntervalSince1970)]=sample
            } else if let stats=(item["stats"] ?? (item["result"] as? JSON)?["stats"]) as? JSON {
                let at=time ?? f.stamp
                let models=stats["models"] as? [String:JSON]
                let rows=models?.compactMap{name,row in GeminiSample(row,at:at,headless:true,model:name)} ?? []
                if !rows.isEmpty {summary=rows}
                else if let row=GeminiSample(stats,at:at,headless:true) {summary=[row]}
            }
        }
        if f.file.pathExtension=="json" {
            guard f.size<=16*1024*1024,let item=dict(try Data(contentsOf:f.file,options:.mappedIfSafe)) else {throw CocoaError(.fileReadCorruptFile)}
            if let messages=item["messages"] as? [JSON] {for message in messages {accept(message)}}
            accept(item)
        } else {
            let input=try FileHandle(forReadingFrom:f.file)
            defer {try? input.close()}
            let keys=["tokens","usageMetadata","stats"].map{Data(("\""+$0+"\"").utf8)}
            try lines(input,limit:1024*1024){line in
                if keys.contains(where:{line.range(of:$0) != nil}),let item=dict(line) {accept(item)}
            }
        }
        // The terminal summary may repeat the same model messages.
        func record(_ sample:GeminiSample) {
            m.record(sample.total,sample.at.timeIntervalSince1970,cache:sample.cache,split:sample.split,model:sample.apiModel)
        }
        if seen.isEmpty {summary.forEach(record)} else {seen.values.forEach(record)}
    }
}
