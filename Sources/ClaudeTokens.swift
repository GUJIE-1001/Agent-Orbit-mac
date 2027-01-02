import Foundation

// Claude Desktop and Code share the weekly allowance. Count only increments
// that overlap an observed chat reply, never the whole first sample.
struct ClaudeLedger:Codable {
    static func weekly(_ plan:String?)->Int? {
        switch plan {
        case "Pro":return 818_000_000
        case "Max":return 4_090_000_000
        case "Ultra":return 8_080_000_000
        default:return nil
        }
    }

    private struct Reply:Codable,Equatable {let start:Date,end:Date}
    private struct Change:Codable {
        let from:Date,through:Date,amount:Int
        var code=0
        var starts=[Date]()
    }
    private var last:ClaudeReading?
    private var changes=[Change]()
    private var replies=[Reply]()
    private var history=ChatTotals()
    var needsCode:Bool {!replies.isEmpty || !changes.isEmpty}

    private mutating func archive() {
        history=totals()
        for key in history.turns.keys.sorted().dropLast(64) {history.turns[key]=nil}
        changes.removeAll(keepingCapacity:true)
        last=nil
    }

    @discardableResult
    mutating func record(_ readings:[ClaudeReading],plan:String?,events:[ResultEvent]=[],
                         code:[Date:Int]=[:])->Bool {
        if let tier=plan ?? readings.last?.plan,Self.weekly(tier)==nil {
            guard last != nil || !replies.isEmpty else {return false}
            archive()
            replies.removeAll()
            return true
        }
        var changed=false
        if let latest=readings.last,let previous=last,previous.scope != latest.scope,latest.at>previous.at {
            archive()
            replies.removeAll()
            changed=true
        }
        for e in events where e.job.agent == .claude && !e.job.isClaudeCode && e.end != .stop && e.end != .fail {
            let item=Reply(start:e.job.start,end:e.at)
            guard item.start<=item.end,!replies.contains(item) else {continue}
            replies.append(item)
            changed=true
        }
        // A sample can arrive either before or after the completion signal.
        // Replayed local history fills gaps without crediting a previous week.
        if let latest=readings.last,latest.at > (last?.at ?? .distantPast),Self.weekly(plan ?? latest.plan) != nil {
            for point in readings where point.scope==latest.scope && point.at > (last?.at ?? .distantPast) {
                guard let previous=last else {last=point;changed=true;continue}
                let rollover=abs(point.reset.timeIntervalSince(previous.reset))>=180
                if rollover {
                    guard point.reset>previous.reset,point.at>=previous.reset.addingTimeInterval(-180) else {continue}
                    archive()
                    replies.removeAll{$0.end<previous.reset}
                }
                let before=rollover ? 0:previous.used
                guard point.used>=before else {continue}
                last=point
                if point.used==before && !rollover {continue}
                changed=true
                guard point.used>before,let weekly=Self.weekly(point.plan ?? plan) else {continue}
                let from=rollover ? max(previous.reset,point.reset.addingTimeInterval(-604800)):previous.at
                guard from<point.at else {continue}
                let amount=weekly*(point.used-before)/1_000_000
                changes.append(Change(from:from,through:point.at,amount:amount))
            }
        }
        if changed {
            // Keep a short delay allowance for the desktop meter. A single
            // reply may span several samples but never an earlier increase.
            var boundary=Date.distantPast
            for i in changes.indices {
                let c=changes[i],start=max(boundary,c.from.addingTimeInterval(-120))
                boundary=c.through
                let matches=replies.filter{$0.start<=c.through && $0.end>start}.map(\.start)
                if !matches.isEmpty {changes[i].starts=Array(Set(c.starts+matches)).sorted()}
            }
            if let last {
                replies.removeAll{$0.end<last.at.addingTimeInterval(-7200)}
                changes.removeAll{$0.starts.isEmpty && $0.through<last.at.addingTimeInterval(-7200)}
            }
            if replies.count>256 {replies.removeFirst(replies.count-256)}
        }
        // Reconcile late or revised local Code logs by timestamp. Exact Code
        // tokens remain in their own buckets, even when larger than a delta.
        if !code.isEmpty && changes.contains(where:{!$0.starts.isEmpty}) {
            var index=0
            let calls=code.sorted{$0.key<$1.key}
            for i in changes.indices where !changes[i].starts.isEmpty {
                let c=changes[i]
                var amount=0
                while index<calls.count && calls[index].key<=c.through {
                    if calls[index].key>c.from {amount+=calls[index].value}
                    index+=1
                }
                if amount != c.code {changes[i].code=amount;changed=true}
            }
        }
        return changed
    }

    func totals(calendar:Calendar = .current)->ChatTotals {
        var result=history
        for c in changes where !c.starts.isEmpty && c.amount>c.code {
            let n=c.amount-c.code,count=c.starts.count
            for (i,start) in c.starts.enumerated() {
                let part=n/count+(i<n%count ? 1:0)
                guard let hour=calendar.dateInterval(of:.hour,for:start)?.start else {continue}
                result.hours[Int(hour.timeIntervalSince1970),default:0]+=part
                result.turns[start,default:0]+=part
            }
        }
        return result
    }
}

// One record per assistant message, grouped by the preceding human input.
// Tool responses and partial updates do not start a new task.
struct ClaudeCall:Codable,Equatable {
    let id:String,start:Date
    var at:Date
    var prompt:Int?,output:Int?,read:Int?,write:Int?
    var deep=false,observedStart=false
    var apiModel:String?
    private(set) var conflictingModels:Bool?
    private var input:Int {(prompt ?? 0)+(read ?? 0)+(write ?? 0)}
    var amount:Int {input+(output ?? 0)}
    var cache:CacheSample? {prompt==nil ? nil:CacheSample.measured(read,input)}
    var deepOutput:Int? {deep && prompt != nil ? output:nil}
    var split:NativeSplit? {
        guard prompt != nil,let output else {return nil}
        return NativeSplit(input:input,output:output)
    }

    // Streaming snapshots can supply output later than the cache breakdown.
    // A bare prompt count and a split uncached count have different units.
    mutating func merge(_ next:Self) {
        let detailed=read != nil || write != nil
        let nextDetailed=next.read != nil || next.write != nil
        func maximum(_ lhs:Int?,_ rhs:Int?)->Int? {
            guard let lhs,let rhs else {return lhs ?? rhs}
            return max(lhs,rhs)
        }
        if detailed==nextDetailed {prompt=maximum(prompt,next.prompt)}
        else if nextDetailed,let value=next.prompt {prompt=value}
        output=maximum(output,next.output)
        read=maximum(read,next.read)
        write=maximum(write,next.write)
        at=max(at,next.at)
        deep=deep || next.deep
        if let model=next.apiModel,conflictingModels != true {
            if let apiModel,apiModel != model {conflictingModels=true;self.apiModel=nil}
            else {apiModel=model}
        }
    }
}
struct ClaudeLog {
    private(set) var start:Date?
    private var messages:[String:ClaudeCall]
    init(previous:[ClaudeCall]=[],start:Date?=nil) {
        self.start=start
        messages=Dictionary(previous.map{($0.id,$0)},uniquingKeysWith:{_,new in new})
    }
    var calls:[ClaudeCall] {messages.values.sorted{$0.at<$1.at}}

    mutating func accept(_ item:JSON) {
        guard let message=item["message"] as? JSON,let time=unix(item["timestamp"]),
              time.timeIntervalSince1970>0,time.timeIntervalSinceNow<300 else {return}
        if item["type"] as? String=="user" {
            guard item["isMeta"] as? Bool != true,item["toolUseResult"]==nil else {return}
            let content=message["content"]
            if content is String || (content as? [JSON])?.contains(where:{$0["type"] as? String=="text"})==true {
                start=time
            }
            return
        }
        guard item["type"] as? String=="assistant",let usage=message["usage"] as? JSON else {return}
        let rawID=(message["id"] as? String).flatMap{!$0.isEmpty ? $0:nil}
            ?? (item["requestId"] as? String).flatMap{!$0.isEmpty ? "req:"+$0:nil}
        guard let id=rawID,id.utf8.count<=200 else {return}
        var invalid=false
        func field(_ source:JSON,_ key:String)->Int? {
            guard let raw=source[key],!(raw is NSNull) else {return nil}
            guard let num=raw as? NSNumber,CFGetTypeID(num) != CFBooleanGetTypeID(),
                  let n=num as? Int,(0...1_000_000_000).contains(n) else {invalid=true;return nil}
            return n
        }
        let old=messages[id]
        var next=ClaudeCall(id:id,start:old?.start ?? min(start ?? time,time),at:time)
        next.observedStart=start.map{$0<=time} ?? false
        next.prompt=field(usage,"input_tokens")
        next.output=field(usage,"output_tokens")
        next.read=field(usage,"cache_read_input_tokens")
        next.write=field(usage,"cache_creation_input_tokens")
        if next.write==nil,let writes=usage["cache_creation"] as? JSON {
            let short=field(writes,"ephemeral_5m_input_tokens"),long=field(writes,"ephemeral_1h_input_tokens")
            if short != nil || long != nil {next.write=(short ?? 0)+(long ?? 0)}
        }
        guard !invalid,next.amount>0 else {return}
        // A Claude Code client can use the DeepSeek Messages endpoint. Only
        // attribute explicit model names, never infer a provider from a key.
        let model=(message["model"] as? String)?.lowercased()
        next.apiModel=APIRates.canonical(model)
        next.deep=model?.hasPrefix("deepseek-")==true
        if var old {old.merge(next);messages[id]=old}
        else {messages[id]=next}
    }
}
