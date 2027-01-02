import CoreServices
import Foundation

// Output recorded during the trailing ten seconds. These are usage reports,
// not decoded text chunks; the clock is the reporter's timestamp. No rate
// sample is persisted or written back to any part of the usage ledger.
struct OutputWindow {
    enum Source:Hashable {case native(Agent),provider(ProviderID),harness}
    struct Mark {
        let source:Source,id:String,at:Date,count:Int
        var total:Int?=nil
        var contextUsed:Int?=nil
        var capacity:Int?=nil
        var contextOnly=false
        var duration:TimeInterval?=nil
        var turnID:String?=nil
        var originalDate:Date?=nil
    }
    private struct Key:Hashable {let source:Source,id:String}
    private var high=[Key:Mark]()
    private var nextPrune=Date.distantPast
    private var samples=[Mark]()
    private(set) var totals=[Source:Int]()
    private(set) var rates=[Source:Double]()
    fileprivate let since:Date
    private(set) var deadline:Date?
    private let interval:TimeInterval
    init(since:Date,interval:TimeInterval=10) {self.since=since;self.interval=interval}

    private static func validDuration(_ dt:TimeInterval?,tokens:Int)->TimeInterval? {
        guard let dt,dt.isFinite,dt>=0.2,dt<=300,tokens>0 else {return nil}
        // Reject impossible clock-skew spikes (> 2500 tok/s for a single stream).
        guard Double(tokens)/dt <= 2500 else {return nil}
        return dt
    }

    @discardableResult
    mutating func update(_ rows:[Mark],now:Date,observed:((Mark,Int)->Void)?=nil)->Bool {
        if rows.isEmpty && (deadline ?? .distantFuture)>now && (samples.last?.at ?? .distantPast)<=now {return false}
        let previous=totals,previousRates=rates,cutoff=max(since,now.addingTimeInterval(-interval))
        samples.removeAll{$0.at<=cutoff || $0.at>now}
        if now>=nextPrune {
            high=high.filter{now.timeIntervalSince($0.value.at)<120}
            nextPrune=now.addingTimeInterval(high.count>=2048 ? 5:30)
        }
        for row in rows where row.at<=now && (1...1_000_000_000).contains(row.count) {
            let key=Key(source:row.source,id:row.id),old=high[key].flatMap{now.timeIntervalSince($0.at)<120 ? $0:nil}
            let delta=row.count-(old?.count ?? 0)
            guard delta>0,row.at >= (old?.at ?? .distantPast),now.timeIntervalSince(row.at)<120,
                  high.count<2048 || old != nil,samples.count<2048 else {continue}
            let sampleDuration:TimeInterval?
            if let old,old.at>cutoff,row.at>old.at,(row.duration != nil || old.duration != nil) {
                sampleDuration=Self.validDuration(row.at.timeIntervalSince(old.at),tokens:delta)
            } else {
                sampleDuration=Self.validDuration(row.duration,tokens:delta)
            }
            var stored=row
            stored.duration=sampleDuration ?? row.duration
            high[key]=stored
            // A stream may already be in progress when monitoring begins.
            // Its earlier snapshots are baselines, never live activity.
            guard row.at>cutoff else {continue}
            samples.append(Mark(source:row.source,id:row.id,at:row.at,count:delta,duration:sampleDuration))
            observed?(row,delta)
        }
        totals.removeAll(keepingCapacity:true)
        rates.removeAll(keepingCapacity:true)
        deadline=nil
        var timedTokens=[Source:Int](),timedSpan=[Source:TimeInterval](),untimedTokens=[Source:Int]()
        for row in samples {
            totals[row.source,default:0]+=row.count
            if let d=row.duration {
                timedTokens[row.source,default:0]+=row.count
                timedSpan[row.source,default:0]+=d
            } else {
                untimedTokens[row.source,default:0]+=row.count
            }
            deadline=min(deadline ?? .distantFuture,row.at.addingTimeInterval(interval))
        }
        for (src,total) in totals where total>0 {
            if let tTok=timedTokens[src],let span=timedSpan[src],span>0 {
                let uTok=untimedTokens[src] ?? 0
                rates[src]=Double(tTok)/span + Double(uTok)/interval
            } else {
                rates[src]=Double(total)/interval
            }
        }
        // A Harness request may also be reported by the relay. Without a
        // shared response ID choose the larger source in this window.
        if let n=totals.removeValue(forKey:.harness) {
            totals[.provider(.deepseek)]=max(n,totals[.provider(.deepseek)] ?? 0)
        }
        if let r=rates.removeValue(forKey:.harness) {
            rates[.provider(.deepseek)]=max(r,rates[.provider(.deepseek)] ?? 0)
        }
        return previous != totals || previousRates != rates
    }
    func rate(_ source:Source?=nil)->Double? {
        if let source {
            guard let r=rates[source],r>0 else {return nil}
            return r
        }
        let sum=rates.values.reduce(0,+)
        return sum>0 ? sum:nil
    }
}

// An independent file-event cursor keeps the meter live without requesting
// full token indexing, traversing a project or polling a database each second.
final class OutputMonitor {
    var changed:(()->Void)?
    // Only installed while an activity guard is enabled. Reuse the live
    // high-water filter and existing expiry timer for the entire 60s window.
    struct Activity {
        typealias Mark=OutputWindow.Mark
        let additions:[(mark:Mark,delta:Int)]
        let contexts:[Mark]
        let before:[OutputWindow.Source:Int],minute:[OutputWindow.Source:Int]
        let expired:Bool
        let now:Date
    }
    var activity:((Activity)->Void)?
    var collectTurns=false {
        didSet {
            guard oldValue != collectTurns,let tail else {return}
            let enabled=collectTurns
            queue.async {tail.collectTurns=enabled}
        }
    }
    private let home:URL
    private let queue=DispatchQueue(label:"local.orbit.output",qos:.utility)
    private var stream:FSEventStreamRef?
    private var tail:OutputTail?
    private var expiry:Timer?
    private var window=OutputWindow(since:Date())
    private var burn=OutputWindow(since:Date(),interval:60)
    private var contexts=[OutputWindow.Source:(at:Date,free:Int,limit:Int)]()
    private var nextExpiry:Date? {[window.deadline,burn.deadline].compactMap{$0}.min()}
    func perMinute(_ source:OutputWindow.Source?=nil)->Int? {burn.rate(source).map{Int(($0*60).rounded())}}
    func context(_ source:OutputWindow.Source)->(free:Int,limit:Int)? {
        guard let item=contexts[source],-item.at.timeIntervalSinceNow<1800 else {return nil}
        return (item.free,item.limit)
    }
    private var agents=Set<Agent>(),providers=Set<ProviderID>()
    private var revision=0
    init(home:URL=fm.homeDirectoryForCurrentUser) {self.home=home}

    func rate(_ agent:Agent?=nil)->Double? {window.rate(agent.map(OutputWindow.Source.native))}
    func rate(provider id:ProviderID)->Double? {window.rate(.provider(id))}
    // Some writers hold an existing log open for the entire session. Reuse
    // the task monitor's coalesced vnode events as well as directory changes.
    // Both paths share a queue, cursor and output high-water marks.
    func modified(_ files:[String]) {
        guard agents.contains(.openAI),let tail else {return}
        queue.async {autoreleasepool {tail.consume(files)}}
    }
    func sample(_ turn:ProviderTurn) {
        guard providers.contains(turn.provider) else {return}
        let source:OutputWindow.Source=turn.provider == .deepseek ? .harness:.provider(turn.provider)
        let scoped=turn.provider == .deepseek || turn.provider == .minimax
        var rows=turn.outputs.map{OutputWindow.Mark(source:source,id:scoped ? turn.id+"#"+$0.id:$0.id,at:$0.at,count:$0.count,duration:$0.duration)}
        if let n=turn.tokens,n>0,turn.state != .cleared {
            rows.append(.init(source:source,id:"turn:"+turn.id,at:turn.at,count:0,total:n))
        }
        if let used=turn.contextUsed,let limit=turn.contextLimit {
            rows.append(.init(source:source,id:turn.id,at:turn.at,count:0,total:used,contextUsed:used,capacity:limit,contextOnly:true))
        }
        if !rows.isEmpty {accept(rows)}
    }
    func seedContext(_ turn:ProviderTurn) {
        guard let used=turn.contextUsed,let limit=turn.contextLimit,
              -turn.at.timeIntervalSinceNow<1800 else {return}
        let source:OutputWindow.Source=turn.provider == .deepseek ? .harness:.provider(turn.provider)
        accept([.init(source:source,id:"seed:"+turn.id,at:turn.at,count:0,total:used,contextUsed:used,capacity:limit,contextOnly:true)],seed:true)
    }
    func request(_ event:ProviderEvent) {
        guard providers.contains(.deepseek),event.usable else {return}
        accept([.init(source:.provider(.deepseek),id:event.id,at:event.date,count:event.output ?? 0,total:event.total)])
    }
    #if VERIFY
    func preview(_ agent:Agent,output:Int,at:Date=Date(),total:Int?=nil) {
        window=OutputWindow(since:at.addingTimeInterval(-1))
        burn=OutputWindow(since:at.addingTimeInterval(-1),interval:60)
        accept([.init(source:.native(agent),id:"preview",at:at,count:output,total:total)])
    }
    func previewActivity(_ rows:[OutputWindow.Mark],now:Date) {accept(rows,now:now)}
    #endif
    private func accept(_ rows:[OutputWindow.Mark],seed:Bool=false,now:Date=Date()) {
        let previous=nextExpiry
        let notify=seed ? nil:activity
        var sums=[OutputWindow.Mark](),fresh=[OutputWindow.Mark]()
        var additions=[(mark:OutputWindow.Mark,delta:Int)]()
        var paint=window.update(rows,now:now)
        for row in rows {
            if let n=row.contextUsed,let limit=row.capacity,
               limit>0,n>0,n<=limit,limit<=1_000_000_000,row.at<=now,now.timeIntervalSince(row.at)<1800 {
                let key:OutputWindow.Source=row.source == .harness ? .provider(.deepseek):row.source
                if row.at>(contexts[key]?.at ?? .distantPast) {
                    contexts[key]=(row.at,limit-n,limit)
                    if notify != nil,(row.originalDate ?? row.at)>window.since,now.timeIntervalSince(row.at)<60 {
                        fresh.append(row)
                    }
                    paint=true
                }
            }
            if !row.contextOnly,let n=row.total {
                sums.append(.init(source:row.source,id:row.id,at:row.at,count:n,turnID:row.turnID,originalDate:row.originalDate))
            }
        }
        // Expire before adding new measurements. A coalesced write can land
        // after a brief below-threshold gap even if the final sum looks high.
        let expired=notify != nil && (burn.deadline ?? .distantFuture)<=now && burn.update([],now:now)
        if expired {paint=true}
        let before=notify==nil ? [:]:burn.totals
        let since=window.since
        let capture:((OutputWindow.Mark,Int)->Void)?=notify==nil ? nil:{mark,delta in
            if (mark.originalDate ?? mark.at)>since {additions.append((mark,delta))}
        }
        if burn.update(sums,now:now,observed:capture) {paint=true}
        if previous != nextExpiry || expiry?.isValid != true {
            expiry?.invalidate()
            expiry=nil
            if let date=nextExpiry {
                let t=Timer(fire:date,interval:0,repeats:false){[weak self] _ in self?.accept([])}
                t.tolerance=0.1
                RunLoop.main.add(t,forMode:.common)
                expiry=t
            }
        }
        notify?(Activity(additions:additions,contexts:fresh,before:before,minute:burn.totals,expired:expired,now:now))
        if paint {changed?()}
    }

    func watch(_ next:Set<Agent>,providers enabled:Set<ProviderID>=[]) {
        guard agents != next || providers != enabled else {return}
        let preservedContexts=contexts.filter { key,item in
            guard -item.at.timeIntervalSinceNow<1800 else {return false}
            switch key {
            case .native(let a):return next.contains(a)
            case .provider(let p):return enabled.contains(p)
            case .harness:return enabled.contains(.deepseek)
            }
        }
        stop()
        contexts=preservedContexts
        agents=next;providers=enabled
        guard !next.isEmpty else {return}
        let generation=revision
        let tail=OutputTail(home:home,agents:next,deep:enabled.contains(.deepseek),since:Date())
        tail.collectTurns=collectTurns
        self.tail=tail
        tail.emit={ [weak self] marks in
            DispatchQueue.main.async {
                guard let self,self.revision==generation else {return}
                self.accept(marks)
            }
        }
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(tail).toOpaque(),
            retain:{ ptr in
                _=Unmanaged<OutputTail>.fromOpaque(ptr!).retain()
                return ptr
            },release:{ ptr in Unmanaged<OutputTail>.fromOpaque(ptr!).release() },copyDescription:nil)
        let flags=FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents|kFSEventStreamCreateFlagUseCFTypes)
        guard let stream=FSEventStreamCreate(nil,{ _,context,count,paths,_,_ in
            guard let context else {return}
            let tail=Unmanaged<OutputTail>.fromOpaque(context).takeUnretainedValue()
            let changed=Unmanaged<NSArray>.fromOpaque(paths).takeUnretainedValue()
            guard changed.count==count,let list=changed as? [String] else {return}
            autoreleasepool {tail.consume(list)}
        },&context,Array(tail.paths.keys) as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.65,flags)
        else {return}
        FSEventStreamSetDispatchQueue(stream,queue)
        if FSEventStreamStart(stream) {
            self.stream=stream
            queue.async { [weak self] in
                let seeded=autoreleasepool { tail.latestContexts(now:Date()) }
                guard !seeded.isEmpty else {return}
                DispatchQueue.main.async {
                    guard let self,self.revision==generation else {return}
                    self.accept(seeded,seed:true)
                }
            }
        }
        else {FSEventStreamInvalidate(stream);FSEventStreamRelease(stream)}
    }
    func stop() {
        revision+=1
        tail=nil
        expiry?.invalidate();expiry=nil
        window=OutputWindow(since:Date())
        burn=OutputWindow(since:Date(),interval:60);contexts.removeAll()
        agents.removeAll();providers.removeAll()
        if let stream {
            FSEventStreamStop(stream);FSEventStreamInvalidate(stream);FSEventStreamRelease(stream)
            self.stream=nil
        }
    }
    deinit {stop()}
}

final class OutputTail {
    typealias Mark=OutputWindow.Mark
    private let since:Date,deep:Bool
    private(set) var paths=[String:Agent]()
    var emit:(([Mark])->Void)?
    private struct Cursor {
        var inode:ino_t=0,offset:UInt64=0
        var seen=Date.distantPast
        var codex:NativeSplit?
        var last=Date.distantPast
        var unanchored=false
        var requestStart:Date?
        var turnID:String?
    }
    private var cursors=[String:Cursor]()
    var collectTurns=false {
        didSet {
            if !collectTurns {for key in cursors.keys {cursors[key]?.turnID=nil}}
        }
    }
    init(home:URL,agents:Set<Agent>,deep:Bool,since:Date) {
        self.deep=deep;self.since=since
        func watch(_ agent:Agent,_ location:String) {
            if agents.contains(agent) {paths[home.appendingPathComponent(location).standardizedFileURL.path]=agent}
        }
        watch(.openAI,".codex/sessions")
        watch(.claude,".claude/projects")
        watch(.claude,".claude/transcripts")
        for dir in ["local-agent-mode-sessions","claude-code-sessions"] {
            watch(.claude,"Library/Application Support/Claude/"+dir)
        }
        watch(.gemini,".gemini/tmp")
        watch(.antigravity,".gemini/antigravity/brain")
        watch(.antigravity,".gemini/antigravity-ide/brain")
    }

    func consume(_ files:[String]) {
        let marks=read(files,now:Date())
        if !marks.isEmpty {emit?(marks)}
    }

    // Bounded one-shot seed of the single most recent session file (<30 min) per
    // watched native agent so context usage displays immediately without waiting
    // for the next prompt or fabricating live tok/s / tok/min.
    func latestContexts(now:Date=Date())->[Mark] {
        var candidates=[Agent:[(path:String,mtime:Date)]]()
        for (folder,agent) in paths {
            var rootStat=stat()
            guard lstat(folder,&rootStat)==0,rootStat.st_mode & S_IFMT == S_IFDIR else {continue}
            let rootURL=URL(fileURLWithPath:folder,isDirectory:true)
            guard rootURL.resolvingSymlinksInPath().path==rootURL.standardizedFileURL.path,
                  let it=fm.enumerator(at:rootURL,includingPropertiesForKeys:[],options:[.skipsPackageDescendants]) else {continue}
            var budget=256
            while budget>0,let url=it.nextObject() as? URL {
                budget-=1
                var st=stat()
                guard lstat(url.path,&st)==0 else {it.skipDescendants();continue}
                if st.st_mode & S_IFMT == S_IFDIR {
                    let depth = agent == .antigravity ? 4:3
                    if it.level>=depth || ["worktrees","artifacts","attachments","files","images","node_modules","snapshots","chunks",".git"].contains(url.lastPathComponent) {
                        it.skipDescendants()
                    }
                    continue
                }
                guard st.st_mode & S_IFMT == S_IFREG,st.st_size>0 else {continue}
                let mtime=Date(timeIntervalSince1970:Double(st.st_mtimespec.tv_sec)+Double(st.st_mtimespec.tv_nsec)/1_000_000_000)
                guard now.timeIntervalSince(mtime)<1800,mtime.timeIntervalSince(now)<=60 else {continue}
                let path=url.path,name=url.lastPathComponent
                let ok:Bool
                switch agent {
                case .openAI:ok=name.hasPrefix("rollout-") && name.hasSuffix(".jsonl")
                case .claude:ok=name.hasSuffix(".jsonl") && (!folder.contains("/Application Support/") || path.contains("/.claude/projects/") || path.contains("/.claude/transcripts/"))
                case .gemini:ok=TokenIndex.geminiFile(url)
                case .antigravity:
                    let parts=path.dropFirst(folder.count+1).split(separator:"/")
                    ok=parts.count==4 && UUID(uuidString:String(parts[0])) != nil &&
                        parts[1]==".system_generated" && parts[2]=="logs" &&
                        (name=="transcript.jsonl" || name=="transcript_full.jsonl")
                }
                guard ok else {continue}
                candidates[agent,default:[]].append((path,mtime))
            }
        }
        var out=[Mark]()
        for (_,entries) in candidates {
            for entry in entries.sorted(by:{$0.mtime>$1.mtime}).prefix(3) {
                let marks=read([entry.path],now:now,contextSeedOnly:true).filter{$0.capacity != nil && ($0.contextUsed ?? 0)>0}
                if let latest=marks.last {
                    out.append(Mark(source:latest.source,id:"seed:"+latest.id,at:latest.at,count:0,total:latest.contextUsed,
                                    contextUsed:latest.contextUsed,capacity:latest.capacity,contextOnly:true))
                    break
                }
            }
        }
        return out
    }

    func read(_ files:[String],now:Date,contextSeedOnly:Bool=false)->[Mark] {
        let cutoff=max(since,now.addingTimeInterval(-60)),baseline=now.addingTimeInterval(-120)
        var result=[Mark]()
        for path in Set(files) {
            guard let (folder,agent)=paths.first(where:{path.hasPrefix($0.key+"/")}) else {continue}
            let file=URL(fileURLWithPath:path),name=file.lastPathComponent
            switch agent {
            case .openAI:
                guard name.hasPrefix("rollout-"),name.hasSuffix(".jsonl") else {continue}
            case .claude:
                guard name.hasSuffix(".jsonl"),!folder.contains("/Application Support/") ||
                    path.contains("/.claude/projects/") || path.contains("/.claude/transcripts/") else {continue}
            case .gemini:
                if !TokenIndex.geminiFile(file) {continue}
            case .antigravity:
                let parts=path.dropFirst(folder.count+1).split(separator:"/")
                guard parts.count==4,UUID(uuidString:String(parts[0])) != nil,
                      parts[1]==".system_generated",parts[2]=="logs",
                      name=="transcript.jsonl" || name=="transcript_full.jsonl" else {continue}
            }
            guard file.standardizedFileURL.path==path,file.resolvingSymlinksInPath().path==path else {continue}
            let fd=open(path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
            guard fd>=0 else {continue}
            let input=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer {try? input.close()}
            var info=stat()
            guard fstat(fd,&info)==0,info.st_mode & S_IFMT == S_IFREG,info.st_size>0 else {continue}
            let size=UInt64(info.st_size)
            let fileMtime=Date(timeIntervalSince1970:Double(info.st_mtimespec.tv_sec)+Double(info.st_mtimespec.tv_nsec)/1_000_000_000)
            if file.pathExtension=="json" {
                guard size<=2*1024*1024,let blob=try? input.read(upToCount:Int(size)),let data=dict(blob) else {continue}
                var cursor=Cursor()
                for message in (data["messages"] as? [JSON] ?? [data]).suffix(64) {
                    if let sample=gemini(message,file:file,cursor:&cursor,cutoff:contextSeedOnly ? now.addingTimeInterval(-1800):baseline,
                                         now:now,fileMtime:fileMtime,hadPrior:false,contextSeedOnly:contextSeedOnly) {
                        result.append(sample)
                    }
                }
                continue
            }
            var cursor=contextSeedOnly ? Cursor():(cursors[path] ?? Cursor())
            let cap:UInt64=(agent == .antigravity || agent == .claude) ? 1024*1024:256*1024
            let hadPrior = !contextSeedOnly && cursor.inode==info.st_ino && cursor.offset>0 && cursor.offset<=size
            let prior=hadPrior ? cursor.offset:0
            let start=max(prior,size>cap ? size-cap:0)
            if !hadPrior || start>prior {cursor.turnID=nil}
            guard start<size,(try? input.seek(toOffset:start)) != nil,
                  let bytes=try? input.read(upToCount:Int(size-start)),let end=bytes.lastIndex(of:10) else {continue}
            let begin=start>prior ? (bytes.firstIndex(of:10) ?? end):0
            let lineCap=(agent == .antigravity || agent == .claude) ? 1024*1024:256*1024
            let effectiveCutoff=contextSeedOnly ? now.addingTimeInterval(-1800):cutoff
            let effectiveBaseline=contextSeedOnly ? now.addingTimeInterval(-1800):baseline
            for line in bytes[begin..<end].split(separator:10) {
                guard line.count<=lineCap else {continue}
                let mark:Mark?
                switch agent {
                case .openAI:
                    guard line.count<16384 else {continue}
                    if line.range(of:Self.token) != nil {
                        guard let data=dict(Data(line)) else {continue}
                        mark=codex(data,file:name,cursor:&cursor,cutoff:effectiveCutoff,now:now,contextSeedOnly:contextSeedOnly)
                    } else if !contextSeedOnly,(line.range(of:Self.taskStart) != nil || line.range(of:Self.userMsg) != nil ||
                              line.range(of:Self.toolOutput) != nil || (collectTurns &&
                              (line.range(of:Self.taskEnd) != nil || line.range(of:Self.turnAbort) != nil))) {
                        if let data=dict(Data(line)),let at=unix(data["timestamp"]),at<=now {
                            let kind=data["type"] as? String
                            let payload=data["payload"] as? JSON
                            let sub=payload?["type"] as? String
                            if collectTurns,kind=="event_msg",sub=="task_started" {
                                let id=(payload?["root_turn_id"] ?? payload?["turn_id"]) as? String
                                cursor.turnID=id.flatMap{!$0.isEmpty && $0.utf8.count<=256 ? $0:nil}
                            }
                            if kind=="event_msg" && (sub=="task_complete" || sub=="turn_aborted") {cursor.turnID=nil}
                            if (kind=="event_msg" && (sub=="task_started" || sub=="user_message")) ||
                               (kind=="response_item" && sub=="function_call_output") {
                                cursor.requestStart=at
                            }
                        }
                        continue
                    } else {continue}
                case .claude:
                    if line.range(of:Self.output) != nil {
                        guard let data=dict(Data(line)) else {continue}
                        mark=claude(data,file:name,cursor:&cursor,cutoff:effectiveBaseline,now:now,contextSeedOnly:contextSeedOnly)
                    } else if !contextSeedOnly,line.count<65536,line.range(of:Self.userType) != nil {
                        if let data=dict(Data(line)),data["type"] as? String=="user",
                           let at=unix(data["timestamp"]),at<=now {
                            claudeStart(data,file:name,at:at,cursor:&cursor)
                        }
                        continue
                    } else {continue}
                case .gemini,.antigravity:
                    guard let data=dict(Data(line)) else {continue}
                    mark=gemini(data,file:file,cursor:&cursor,cutoff:effectiveBaseline,now:now,
                                fileMtime:fileMtime,hadPrior:hadPrior,contextSeedOnly:contextSeedOnly)
                }
                if let mark {result.append(mark)}
            }
            if !contextSeedOnly {
                cursor.inode=info.st_ino;cursor.offset=start+UInt64(end+1);cursor.seen=now
                cursors[path]=cursor
            }
        }
        if !contextSeedOnly && cursors.count>64 {
            cursors=Dictionary(uniqueKeysWithValues:cursors.sorted{$0.value.seen>$1.value.seen}.prefix(64).map{($0.key,$0.value)})
        }
        return result.sorted{$0.at<$1.at}
    }
    private static let token=Data(#""token_count""#.utf8)
    private static let taskStart=Data(#""task_started""#.utf8)
    private static let taskEnd=Data(#""task_complete""#.utf8)
    private static let turnAbort=Data(#""turn_aborted""#.utf8)
    private static let userMsg=Data(#""user_message""#.utf8)
    private static let toolOutput=Data(#""function_call_output""#.utf8)
    private static let output=Data(#""output_tokens""#.utf8)
    private static let userType=Data(#""user""#.utf8)
    private func measuredSpan(from start:Date?,to end:Date)->TimeInterval? {
        guard let start else {return nil}
        let dt=end.timeIntervalSince(start)
        return dt>=0.2 && dt<=300 ? dt:nil
    }
    private func codex(_ row:JSON,file:String,cursor:inout Cursor,cutoff:Date,now:Date,contextSeedOnly:Bool=false)->Mark? {
        guard row["type"] as? String=="event_msg",let p=row["payload"] as? JSON,
              p["type"] as? String=="token_count",let info=p["info"] as? JSON,
              let at=unix(row["timestamp"]),at<=now,at>=cursor.last else {return nil}
        let recent=CodexUsage(info["last_token_usage"])
        if contextSeedOnly {
            guard at>cutoff,let ctxUsed=recent?.total,let cap=info["model_context_window"] as? Int else {return nil}
            cursor.last=at
            return Mark(source:.native(.openAI),id:file+"@ctx",at:at,count:0,total:ctxUsed,
                        contextUsed:ctxUsed,capacity:cap,contextOnly:true)
        }
        let last=recent?.split
        let amount:Int,id:String
        var burn=recent?.total
        if let sum=CodexUsage(info["total_token_usage"])?.split {
            let previous=cursor.codex
            if let previous {
                guard sum.output>=previous.output,sum.input>=previous.input,sum != previous else {return nil}
            }
            // Never attribute the initial cumulative counter to a new burst.
            // If a baseline predates this window only the last call is safe.
            if let previous {
                let change=sum.output-previous.output+sum.input-previous.input
                burn=burn.map{min(change,$0)} ?? (cursor.last>cutoff ? change:nil)
            }
            let delta=sum.output-(previous?.output ?? 0)
            amount=cursor.unanchored ? 0:last.map{min($0.output,delta)} ?? (cursor.last>cutoff ? delta:0)
            if cursor.unanchored {burn=nil}
            cursor.codex=sum
            cursor.unanchored=false
            id=file+"#"+String(sum.output)+"."+String(sum.input)
        } else {
            guard info["total_token_usage"]==nil || info["total_token_usage"] is NSNull,
                  recent != nil,at>cursor.last else {return nil}
            if let previous=cursor.codex,let last {cursor.codex=previous+last}
            else {cursor.unanchored=true}
            amount=last?.output ?? 0
            id=file+"@"+String(at.timeIntervalSince1970.bitPattern)
        }
        let span=amount>0 ? measuredSpan(from:cursor.requestStart,to:at):nil
        if cursor.requestStart != nil {cursor.requestStart=at}
        cursor.last=at
        guard at>cutoff,amount>0 || (burn ?? 0)>0 else {return nil}
        let explicitCap=info["model_context_window"] as? Int
        return Mark(source:.native(.openAI),id:id,at:at,count:amount,total:burn,
                    contextUsed:recent?.total,
                    capacity:recent?.total != nil ? explicitCap:nil,
                    duration:span,turnID:cursor.turnID)
    }

    private func claudeStart(_ row:JSON,file:String,at:Date,cursor:inout Cursor) {
        cursor.requestStart=at
        guard collectTurns else {return}
        let content=(row["message"] as? JSON)?["content"]
        guard row["isMeta"] as? Bool != true,row["toolUseResult"]==nil,
              content is String || (content as? [JSON])?.contains(where:{$0["type"] as? String=="text"})==true else {return}
        cursor.turnID=file+"@"+String(at.timeIntervalSince1970.bitPattern)
    }

    private func claude(_ row:JSON,file:String,cursor:inout Cursor,cutoff:Date,now:Date,contextSeedOnly:Bool=false)->Mark? {
        if row["type"] as? String=="user" {
            if let at=unix(row["timestamp"]),at<=now {claudeStart(row,file:file,at:at,cursor:&cursor)}
            return nil
        }
        guard let msg=row["message"] as? JSON,let model=(msg["model"] as? String)?.lowercased(),
              let at=unix(row["timestamp"]),at>cutoff,at<=now else {return nil}
        let source:OutputWindow.Source
        if model.hasPrefix("deepseek-"),deep {source = .provider(.deepseek)}
        else if model.hasPrefix("claude-") || model.hasPrefix("anthropic.claude-") ||
                  model.contains(".anthropic.claude-") {source = .native(.claude)}
        else {return nil}
        var log=ClaudeLog()
        log.accept(row)
        guard let call=log.calls.first else {return nil}
        let cap=ModelContextWindow.limit(for:model,explicit:(msg["context_window"] ?? row["context_window"]) as? Int,used:call.amount)
        if contextSeedOnly {
            guard let cap,call.amount>0 else {return nil}
            return Mark(source:source,id:call.deep ? ProviderEvent.deepID(call.id):call.id,at:at,count:0,
                        total:call.amount,contextUsed:call.amount,capacity:cap,contextOnly:true)
        }
        guard let n=call.output,n>0 else {return nil}
        let span=measuredSpan(from:cursor.requestStart,to:at)
        let turn=cursor.turnID
        if let stop=msg["stop_reason"] as? String,["end_turn","stop_sequence"].contains(stop) {
            cursor.requestStart=nil
            cursor.turnID=nil
        }
        return Mark(source:source,id:call.deep ? ProviderEvent.deepID(call.id):call.id,at:at,count:n,total:call.amount,
                    contextUsed:call.amount,capacity:cap,duration:span,turnID:turn)
    }

    private func gemini(_ row:JSON,file:URL,cursor:inout Cursor,cutoff:Date,now:Date,
                        fileMtime:Date,hadPrior:Bool,contextSeedOnly:Bool=false)->Mark? {
        let model=(row["model"] as? String)?.lowercased()
        if file.lastPathComponent.hasPrefix("transcript") {
            let kind=row["type"] as? String
            if kind=="USER_INPUT" || kind=="TOOL_RESULT" || kind=="GENERIC" {
                if let at=unix(row["created_at"]),at<=now {cursor.requestStart=at}
                if collectTurns,kind=="USER_INPUT" {
                    let session=file.pathComponents.dropLast(3).last?.lowercased()
                    cursor.turnID=(row["step_index"] as? Int).flatMap{index in session.map{$0+"#"+String(index)}}
                }
                return nil
            }
            guard row["source"] as? String=="MODEL",kind=="PLANNER_RESPONSE",
                  let model,!model.isEmpty,let step=row["step_index"] as? Int,step>=0,
                  let createdAt=unix(row["created_at"]),createdAt<=now,
                  let n=row["output_tokens"] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),
                  let count=n as? Int,count>0 else {return nil}
            let dir=file.pathComponents.dropLast(3).last?.lowercased() ?? ""
            let input=(row["input_tokens"] as? Int).flatMap{(0...1_000_000_000).contains($0) ? $0:nil}
            let cached=(row["cache_read_tokens"] as? Int).flatMap{(0...1_000_000_000).contains($0) ? $0:nil} ?? 0
            let total=input.map{$0+cached+count}
            let cap=ModelContextWindow.limit(for:model,explicit:row["context_window"] as? Int,used:total)
            if contextSeedOnly {
                guard createdAt>cutoff,let total,let cap else {return nil}
                return Mark(source:.native(.antigravity),id:"ag:\(dir):\(step)",at:min(now,max(createdAt,fileMtime)),count:0,
                            total:total,contextUsed:total,capacity:cap,contextOnly:true)
            }
            let explicitMs=(row["duration_ms"] ?? row["latency_ms"]) as? NSNumber
            let explicit=(explicitMs.map{CFGetTypeID($0) != CFBooleanGetTypeID() ? $0.doubleValue/1000:0}).flatMap{$0>=0.2 && $0<=300 ? $0:nil}
            // Antigravity writes created_at when the planner step STARTS and flushes
            // output_tokens to transcript.jsonl when the step finishes. For live writes
            // (subsequent appends, steps following USER_INPUT/GENERIC, or steps whose
            // thinking time exceeded the trailing window), date completion by file mtime
            // and measure real tok/s over (completion - created_at).
            let liveCompletion = (hadPrior || cursor.requestStart != nil || createdAt <= cutoff) &&
                fileMtime > since && now.timeIntervalSince(fileMtime) <= 10 &&
                fileMtime >= createdAt && fileMtime.timeIntervalSince(createdAt) <= 300
            let at = liveCompletion ? min(now,fileMtime) : createdAt
            guard at>cutoff else {return nil}
            let span:TimeInterval?
            if let explicit {span=explicit}
            else if liveCompletion {span=measuredSpan(from:createdAt,to:at) ?? measuredSpan(from:cursor.requestStart,to:at)}
            else {span=measuredSpan(from:cursor.requestStart,to:at)}
            if cursor.requestStart != nil {cursor.requestStart=at}
            return Mark(source:.native(.antigravity),id:"ag:\(dir):\(step)",at:at,count:count,
                        total:total,contextUsed:total,capacity:cap,duration:span,turnID:cursor.turnID,
                        originalDate:createdAt)
        }
        if row["type"] as? String=="user" {
            if let at=unix(row["timestamp"] ?? row["created_at"]),at<=now {
                cursor.requestStart=at
                if collectTurns {cursor.turnID=file.lastPathComponent+"@"+String(at.timeIntervalSince1970.bitPattern)}
            }
            return nil
        }
        guard model?.hasPrefix("gemini-") ?? (row["type"] as? String=="gemini"),
              row["type"] as? String != "user",row["tokens"] != nil || row["usageMetadata"] != nil,
              let at=unix(row["timestamp"] ?? row["created_at"]),at>cutoff,at<=now,
              let sample=TokenIndex.GeminiSample(row,at:at,headless:false) else {return nil}
        let cap=ModelContextWindow.limit(for:model,explicit:row["context_window"] as? Int,used:sample.total)
        let id=(row["id"] as? String).flatMap{!$0.isEmpty && $0.utf8.count<=256 ? $0:nil}
        if contextSeedOnly {
            guard let cap,sample.total>0 else {return nil}
            return Mark(source:.native(.gemini),id:id ?? String(at.timeIntervalSince1970.bitPattern),at:at,count:0,
                        total:sample.total,contextUsed:sample.total,capacity:cap,contextOnly:true)
        }
        guard let n=sample.split?.output,n>0 else {return nil}
        let explicitMs=(row["duration_ms"] ?? row["latency_ms"] ?? row["durationMs"]) as? NSNumber
        let explicit=(explicitMs.map{CFGetTypeID($0) != CFBooleanGetTypeID() ? $0.doubleValue/1000:0}).flatMap{$0>=0.2 && $0<=300 ? $0:nil}
        let span=explicit ?? measuredSpan(from:cursor.requestStart,to:at)
        if cursor.requestStart != nil {cursor.requestStart=at}
        return Mark(source:.native(.gemini),id:id ?? String(at.timeIntervalSince1970.bitPattern),at:at,count:n,
                    total:sample.total,contextUsed:sample.total,capacity:cap,duration:span,turnID:cursor.turnID)
    }
}
