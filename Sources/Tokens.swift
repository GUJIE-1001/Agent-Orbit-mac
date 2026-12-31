import Foundation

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

struct TokenSeries {
    let dates:[Date]
    let unit:Calendar.Component
    var values:[Int]
    var totals:[Agent:Int]
    var profile:AccountTokens?
    var shown:Int
    func count(_ agent:Agent?)->Int? {
        if let agent {return totals[agent]}
        return totals.isEmpty ? nil : totals.values.reduce(0,+)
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
    var turns=[String:Int]()
    var incomplete=false
    var account:AccountTokens?
    var gravityHours=[Int:Int]()
    var gravitySteps=0
    var gravityTokens:Int {gravityHours.values.reduce(0,+)}
    var gravityHistory=[ResultEvent]()
    var chat=ChatTotals()
    var claudeChat=ChatTotals()
    var codeTimes=[Date:Int]()
    var codeHistory=[ResultEvent]()
    var indexedHistory:[ResultEvent] {gravityHistory+codeHistory}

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

    func series(_ span:TokenSpan,agent:Agent?=nil,now:Date=Date(),calendar c:Calendar = .current)->TokenSeries {
        let today=c.startOfDay(for:now), tomorrow=c.date(byAdding:.day,value:1,to:today)!
        // Each period uses one Codex source. A profile may already include
        // today's local activity, so never add session totals to the profile.
        var sources=hours
        if !chat.hours.isEmpty {sources[.gemini,default:[:]].merge(chat.hours,uniquingKeysWith:+)}
        if !claudeChat.hours.isEmpty {sources[.claude,default:[:]].merge(claudeChat.hours,uniquingKeysWith:+)}
        let profile=span == .today || (span != .all && account?.latest==nil) ? nil:account
        if let profile {sources[.openAI]=profile.days}
        let start:Date, unit:Calendar.Component
        switch span {
        case .today:start=today;unit = .hour
        case .week:start=c.date(byAdding:.day,value:-6,to:today)!;unit = .day
        case .month:start=c.date(byAdding:.month,value:-1,to:tomorrow)!;unit = .day
        case .year:start=c.date(byAdding:.year,value:-1,to:tomorrow)!;unit = .month
        case .all:
            let earliest=sources.compactMap{a,rows in agent == nil || agent==a ? rows.keys.min():nil}.min()
            start=earliest.map{min(today,c.startOfDay(for:Date(timeIntervalSince1970:Double($0))))} ?? today
            unit=(c.dateComponents([.day],from:start,to:today).day ?? 0)<45 ? .day:.month
        }
        var dates=[Date](), bins=[Int:Int]()
        var d=c.dateInterval(of:unit,for:start)!.start
        while d<tomorrow {
            bins[Int(d.timeIntervalSince1970)]=dates.count
            dates.append(d)
            d=c.date(byAdding:unit,value:1,to:d)!
        }
        let includesCodex=agent==nil || agent == .openAI
        var series=TokenSeries(dates:dates,unit:unit,values:Array(repeating:0,count:dates.count),totals:[:],
                               profile:includesCodex ? profile:nil,shown:dates.count)
        // The selected agent can have a much shorter history than the rest.
        // Its first chart point must not cut off the other sidebar totals.
        let first=span == .all ? Int.min:Int(start.timeIntervalSince1970)
        let last=Int(tomorrow.timeIntervalSince1970)
        var latest=Int.min
        for (a,rows) in sources where !rows.isEmpty {
            var sum:Int?
            for (time,n) in rows where time>=first && time<last {
                sum=(sum ?? 0)+n
                guard agent == nil || agent==a else {continue}
                latest=max(latest,time)
                let aligned=unit == .hour || (unit == .day && a == .openAI && profile != nil)
                let bucket=aligned ? time:Int(c.dateInterval(of:unit,for:Date(timeIntervalSince1970:Double(time)))!.start.timeIntervalSince1970)
                if let i=bins[bucket] {series.values[i]+=n}
            }
            series.totals[a]=sum
        }
        if span == .all,let total=profile?.lifetime {series.totals[.openAI]=total}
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
private struct MeterFile:Codable {
    var size:UInt64=0, offset:UInt64=0
    var stamp=Date.distantPast
    var turn:String?
    var previous:Int?
    struct GravityTurn:Codable {
        let index:Int,start:Date
        var end:Date,amount:Int,failed:Bool
    }
    var gravityTurns:[GravityTurn]?
    var codeCalls:[ClaudeCall]?
    var codeStart:Date?
    var gravitySteps:Int?
    var hours=[Int:Int](), turns=[String:Int]()

    @discardableResult mutating func record(_ n:Int,_ timestamp:Any?)->Date? {
        guard n>0,n<1_000_000_000_000,let s=timestamp as? String,
              let date=unix(s),date.timeIntervalSince1970>0,
              date.timeIntervalSinceNow<300,
              let hour=Calendar.current.dateInterval(of:.hour,for:date)?.start else {return nil}
        hours[Int(hour.timeIntervalSince1970),default:0]+=n
        if let turn {turns[turn,default:0]+=n}
        if let count=gravitySteps {gravitySteps=count+1}
        return date
    }

    mutating func codex(_ data:Data) {
        guard data.count<16384,let obj=dict(data),obj["type"] as? String=="event_msg",
              let p=obj["payload"] as? JSON else {return}
        switch p["type"] as? String {
        case "task_started":
            turn=(p["root_turn_id"] as? String) ?? (p["turn_id"] as? String)
        case "token_count":
            guard let info=p["info"] as? JSON,
                  let total=(info["total_token_usage"] as? JSON)?["total_tokens"] as? Int,total>=0 else {return}
            defer {previous=total}
            guard total != previous else {return}
            // A resumed file may begin with millions of inherited tokens.
            let last=(info["last_token_usage"] as? JSON)?["total_tokens"] as? Int
            let amount:Int
            if let prior=previous,total>prior {amount=total-prior}
            else {amount=last ?? (previous == nil ? total:0)}
            record(amount,obj["timestamp"])
        default:break
        }
    }
}

// Bounded line reader. A partial write is retried from its line start on the next change.
@discardableResult private func lines(_ handle:FileHandle,from offset:UInt64=0,limit:Int,
                                     _ consume:(Data)->Void) throws -> UInt64 {
    var cursor=offset, complete=offset, partial=Data(), skip=false
    if offset>0 {try handle.seek(toOffset:offset)}
    while let chunk=try handle.read(upToCount:131072),!chunk.isEmpty {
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

final class TokenIndex {
    private struct Source {
        let file:URL,agent:Agent,key:String
        let size:UInt64,stamp:Date
    }
    private let root:URL, cache:URL?, helper:URL?
    private var meters=[String:MeterFile]()
    private var sources=[Source]()
    private var active=[Int]()
    private var zone=TimeZone.current.identifier
    private var lastSave=Date.distantPast
    private var loaded=false
    private var last=TokenBook()
    private(set) var scanned=0
    init(root:URL=URL(fileURLWithPath:home),
         cache:URL?=fm.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("local.clearlove.AgentIsland/tokens-v2.plist"),
         helper:URL?=Bundle.main.url(forResource:"Archive",withExtension:"cjs")) {
        self.root=root;self.cache=cache;self.helper=helper
    }
    private func inventory()->[Source] {
        var result=[Source](),seen=Set<String>()
        for (a,folder) in [(Agent.openAI,".codex/sessions"),(.openAI,".codex/archived_sessions"),
                           (.claude,".claude/projects"),(.gemini,".gemini/tmp")] {
            let base=root.appendingPathComponent(folder)
            guard let list=fm.enumerator(at:base,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles]) else {continue}
            for case let file as URL in list {
                if a == .gemini && file.hasDirectoryPath && list.level==2 &&
                    file.lastPathComponent != "chats" {list.skipDescendants();continue}
                let name=file.lastPathComponent
                switch a {
                case .openAI:
                    guard name.hasPrefix("rollout-"),name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst") else {continue}
                case .claude:guard name.hasSuffix(".jsonl") else {continue}
                case .gemini:guard name.hasPrefix("session-"),name.hasSuffix(".json") || name.hasSuffix(".jsonl") else {continue}
                }
                guard let src=source(file,a),seen.insert(src.key).inserted else {continue}
                result.append(src)
            }
        }
        // The two transcripts and their chunks contain the same model calls.
        // Select one stream per conversation, without traversing artifacts.
        let brain=root.appendingPathComponent(".gemini/antigravity/brain")
        if let dirs=try? fm.contentsOfDirectory(at:brain,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) {
            for dir in dirs where UUID(uuidString:dir.lastPathComponent) != nil {
                let logs=dir.appendingPathComponent(".system_generated/logs")
                guard logs.resolvingSymlinksInPath().path==logs.path else {continue}
                for name in ["transcript.jsonl","transcript_full.jsonl"] {
                    guard let src=source(logs.appendingPathComponent(name),.gemini),src.size>0 else {continue}
                    if seen.insert(src.key).inserted {result.append(src)}
                    break
                }
            }
        }
        return result
    }
    private func source(_ u:URL,_ a:Agent)->Source? {
        guard let attr=try? fm.attributesOfItem(atPath:u.path),attr[.type] as? FileAttributeType == .typeRegular,
              let bytes=attr[.size] as? UInt64,let stamp=attr[.modificationDate] as? Date,
              let ino=attr[.systemFileNumber] as? UInt64,let born=attr[.creationDate] as? Date else {return nil}
        return Source(file:u,agent:a,key:"\(a.rawValue)-\(ino)-\(born.timeIntervalSince1970)",size:bytes,stamp:stamp)
    }
    // Only the utility queue calls this. Compact idle mode never walks session folders.
    func read(full:Bool=true)->TokenBook {
        let tz=TimeZone.current.identifier
        let cold = !loaded || zone != tz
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
        var archived=[Source](),failed = !discover && last.incomplete,changed=false
        if discover {
            sources=inventory()
            active=sources.indices.filter{ -sources[$0].stamp.timeIntervalSinceNow<86400 && sources[$0].file.pathExtension != "zst" }
            let keys=Set(sources.map(\.key))
            let before=meters.count
            for key in meters.keys.filter({!keys.contains($0)}) {meters.removeValue(forKey:key)}
            changed=before != meters.count
        }
        let work=discover ? sources:updates.map{sources[$0]}
        for f in work {
            if let existing=meters[f.key],existing.size==f.size,existing.stamp==f.stamp,
               existing.gravitySteps==nil || existing.gravityTurns != nil,
               f.agent != .claude || existing.codeCalls != nil {continue}
            scanned+=1
            changed=true
            if f.file.pathExtension=="zst" {archived.append(f);continue}
            do {
                var m=MeterFile()
                if f.agent == .openAI {
                    if let old=meters[f.key],old.size<f.size {m=old}
                    let input=try FileHandle(forReadingFrom:f.file)
                    defer {try? input.close()}
                    let at=try lines(input,from:m.offset,limit:16384) { data in
                        guard data.prefix(144).range(of:Self.event) != nil,
                              data.prefix(144).range(of:Self.count) != nil || data.prefix(144).range(of:Self.start) != nil else {return}
                        m.codex(data)
                    }
                    m.offset=at
                } else if f.agent == .gemini && f.file.lastPathComponent.hasPrefix("transcript") {
                    try readGravity(f.file,&m)
                } else if f.agent == .claude {
                    if let old=meters[f.key],old.size<f.size,old.codeCalls != nil {m=old}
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
                meters[f.key]=m
            } catch {failed=true}
        }
        if !archived.isEmpty {failed = !unpack(archived) || failed}
        if !cold && !changed && failed==last.incomplete {return last}
        var book=TokenBook()
        book.incomplete=failed
        var seenCode=Set<String>()
        let recent=Date().addingTimeInterval(-8*86400)
        let calendar=Calendar.current
        for f in sources {
            guard let m=meters[f.key] else {continue}
            if let calls=m.codeCalls {
                var tasks=[Date:(Date,Int)]()
                for call in calls where seenCode.insert(call.id).inserted {
                    guard let hour=calendar.dateInterval(of:.hour,for:call.at)?.start else {continue}
                    book.hours[.claude,default:[:]][Int(hour.timeIntervalSince1970),default:0]+=call.amount
                    if call.at>=recent {book.codeTimes[call.at,default:0]+=call.amount}
                    let prior=tasks[call.start]
                    tasks[call.start]=(max(prior?.0 ?? call.at,call.at),(prior?.1 ?? 0)+call.amount)
                }
                for (start,(end,n)) in tasks.sorted(by:{$0.value.0>$1.value.0}).prefix(32) {
                    let id="cc:\(f.key):\(start.timeIntervalSince1970)"
                    let job=Job(id:id,agent:.claude,title:"",start:start)
                    book.codeHistory.append(ResultEvent(job:job,end:.done,at:end))
                    book.turns[id]=n
                }
                continue
            }
            if let steps=m.gravitySteps {
                book.gravitySteps+=steps
                book.gravityHours.merge(m.hours,uniquingKeysWith:+)
                let conversation=f.file.pathComponents.dropLast(3).last ?? f.key
                for turn in m.gravityTurns ?? [] {
                    let id="ag:\(conversation):\(turn.index)"
                    let job=Job(id:id,agent:.gemini,title:"",start:turn.start)
                    book.gravityHistory.append(ResultEvent(job:job,end:turn.failed ? .fail:.done,at:turn.end))
                    book.turns[id]=turn.amount
                }
            }
            for (time,n) in m.hours {book.hours[f.agent,default:[:]][time,default:0]+=n}
            for (id,n) in m.turns {book.turns[id,default:0]+=n}
        }
        book.codeHistory.sort{$0.at==$1.at ? $0.job.id<$1.job.id:$0.at>$1.at}
        for e in book.codeHistory.dropFirst(32) {book.turns.removeValue(forKey:e.job.id)}
        book.codeHistory=Array(book.codeHistory.prefix(32))
        book.gravityHistory.sort{$0.at==$1.at ? $0.job.id<$1.job.id:$0.at>$1.at}
        book.gravityHistory=Array(book.gravityHistory.prefix(32))
        if changed && (!archived.isEmpty || -lastSave.timeIntervalSinceNow>30),let cache {
            let encoder=PropertyListEncoder()
            encoder.outputFormat = .binary
            var saved=meters
            saved["tz:"+zone]=MeterFile()
            try? fm.createDirectory(at:cache.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try? encoder.encode(saved).write(to:cache,options:.atomic)
            lastSave=Date()
        }
        last=book
        return book
    }
    private static let event=Data(#""type":"event_msg""#.utf8)
    private static let count=Data(#""type":"token_count""#.utf8)
    private static let start=Data(#""type":"task_started""#.utf8)

    private func unpack(_ files:[Source])->Bool {
        guard let helper else {return false}
        let node="/Applications/ChatGPT.app/Contents/Resources/node"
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
        var steps=[Int:(String,Int,Bool)](),starts=[Int:Date]()
        // Updated steps replace earlier snapshots. Keep no conversation content.
        try lines(input,limit:1024*1024) {line in
            guard line.range(of:Self.gravityKey) != nil || line.range(of:Self.userKey) != nil,
                  let row=dict(line),let index=row["step_index"] as? Int,index>=0,
                  let time=row["created_at"] as? String else {return}
            if row["type"] as? String=="USER_INPUT",let date=unix(time) {starts[index]=date;return}
            guard row["source"] as? String=="MODEL",row["type"] as? String=="PLANNER_RESPONSE",
                  let model=row["model"] as? String,model.lowercased().hasPrefix("gemini-") else {return}
            var total=0
            for key in ["input_tokens","cache_read_tokens","output_tokens"] {
                guard let number=row[key] as? NSNumber,CFGetTypeID(number) != CFBooleanGetTypeID(),
                      let n=number as? Int,(0...1_000_000_000).contains(n) else {return}
                total+=n
            }
            if total>0 {steps[index]=(time,total,row["status"] as? String=="ERROR")}
        }
        // A user turn can span many model calls. System-only conversations
        // form one task. An edited step contributes only its last valid usage.
        m.gravitySteps=0
        var turns=[MeterFile.GravityTurn](),boundary = -1
        for i in Set(starts.keys).union(steps.keys).sorted() {
            if starts[i] != nil {boundary=i}
            guard let (time,n,failed)=steps[i],let date=m.record(n,time) else {continue}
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
    private func readGemini(_ f:Source,_ m:inout MeterFile) throws {
        var seen=[String:(String,Int)]()
        func accept(_ item:JSON) {
            guard let time=item["timestamp"] as? String else {return}
            if item["type"] as? String=="gemini",
                      let usage=item["tokens"] as? JSON,let n=usage["total"] as? Int {
                seen[item["id"] as? String ?? time]=(time,n)
            }
        }
        if f.file.pathExtension=="json" {
            guard f.size<=16*1024*1024,let messages=dict(try Data(contentsOf:f.file,options:.mappedIfSafe))?["messages"] as? [JSON] else {throw CocoaError(.fileReadCorruptFile)}
            for item in messages {accept(item)}
        } else {
            let input=try FileHandle(forReadingFrom:f.file)
            defer {try? input.close()}
            let key=Data(#""tokens""#.utf8)
            try lines(input,limit:1024*1024){line in
                if line.range(of:key) != nil,let item=dict(line) {accept(item)}
            }
        }
        for (time,n) in seen.values {m.record(n,time)}
    }
}
