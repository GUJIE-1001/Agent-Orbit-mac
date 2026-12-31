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

struct TokenBook:Equatable {
    var hours=[Agent:[Int:Int]]()
    var turns=[String:Int]()
    var incomplete=false
    var account:AccountTokens?

    func series(_ span:TokenSpan,agent:Agent?=nil,now:Date=Date(),calendar c:Calendar = .current)->TokenSeries {
        let today=c.startOfDay(for:now), tomorrow=c.date(byAdding:.day,value:1,to:today)!
        // Each period uses one Codex source. A profile may already include
        // today's local activity, so never add session totals to the profile.
        var sources=hours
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
        let first=Int(start.timeIntervalSince1970), last=Int(tomorrow.timeIntervalSince1970)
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
    var hours=[Int:Int](), turns=[String:Int]()

    mutating func record(_ n:Int,_ timestamp:Any?) {
        guard n>0,n<1_000_000_000_000,let s=timestamp as? String,
              let date=unix(s),date.timeIntervalSince1970>0,
              date.timeIntervalSinceNow<300,
              let hour=Calendar.current.dateInterval(of:.hour,for:date)?.start else {return}
        hours[Int(hour.timeIntervalSince1970),default:0]+=n
        if let turn {turns[turn,default:0]+=n}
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
            if let existing=meters[f.key],existing.size==f.size,existing.stamp==f.stamp {continue}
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
                } else {try readClient(f,&m)}
                m.size=f.size;m.stamp=f.stamp
                meters[f.key]=m
            } catch {failed=true}
        }
        if !archived.isEmpty {failed = !unpack(archived) || failed}
        if !cold && !changed && failed==last.incomplete {return last}
        var book=TokenBook()
        book.incomplete=failed
        for f in sources {
            guard let m=meters[f.key] else {continue}
            for (time,n) in m.hours {book.hours[f.agent,default:[:]][time,default:0]+=n}
            for (id,n) in m.turns {book.turns[id,default:0]+=n}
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

    private func readClient(_ f:Source,_ m:inout MeterFile) throws {
        var seen=[String:(String,Int)]()
        func accept(_ item:JSON) {
            guard let time=item["timestamp"] as? String else {return}
            if f.agent == .claude, item["type"] as? String=="assistant",
               let message=item["message"] as? JSON,let usage=message["usage"] as? JSON,
               let id=message["id"] as? String {
                let n=["input_tokens","output_tokens","cache_read_input_tokens","cache_creation_input_tokens"]
                    .reduce(0){$0+min(1_000_000_000,max(0,usage[$1] as? Int ?? 0))}
                seen[id]=(time,n)
            } else if f.agent == .gemini,item["type"] as? String=="gemini",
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
            let key=Data((f.agent == .claude ? #""usage""#:#""tokens""#).utf8)
            try lines(input,limit:1024*1024){line in
                if line.range(of:key) != nil,let item=dict(line) {accept(item)}
            }
        }
        for (time,n) in seen.values {m.record(n,time)}
    }
}
