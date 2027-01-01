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
        var capacity:Int?=nil
        var contextOnly=false
    }
    private struct Key:Hashable {let source:Source,id:String}
    private var high=[Key:Mark]()
    private var nextPrune=Date.distantPast
    private var samples=[Mark]()
    private(set) var totals=[Source:Int]()
    private let since:Date
    private(set) var deadline:Date?
    private let interval:TimeInterval
    init(since:Date,interval:TimeInterval=10) {self.since=since;self.interval=interval}

    @discardableResult
    mutating func update(_ rows:[Mark],now:Date)->Bool {
        if rows.isEmpty && (deadline ?? .distantFuture)>now && (samples.last?.at ?? .distantPast)<=now {return false}
        let previous=totals,cutoff=max(since,now.addingTimeInterval(-interval))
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
            high[key]=row
            // A stream may already be in progress when monitoring begins.
            // Its earlier snapshots are baselines, never live activity.
            guard row.at>cutoff else {continue}
            samples.append(Mark(source:row.source,id:row.id,at:row.at,count:delta))
        }
        totals.removeAll(keepingCapacity:true)
        deadline=nil
        for row in samples {
            totals[row.source,default:0]+=row.count
            deadline=min(deadline ?? .distantFuture,row.at.addingTimeInterval(interval))
        }
        // A Harness request may also be reported by the relay. Without a
        // shared response ID choose the larger source in this window.
        if let n=totals.removeValue(forKey:.harness) {
            totals[.provider(.deepseek)]=max(n,totals[.provider(.deepseek)] ?? 0)
        }
        return previous != totals
    }
    func rate(_ source:Source?=nil)->Double? {
        let n=source.map{totals[$0] ?? 0} ?? totals.values.reduce(0,+)
        return n>0 ? Double(n)/interval:nil
    }
}

// An independent file-event cursor keeps the meter live without requesting
// full token indexing, traversing a project or polling a database each second.
final class OutputMonitor {
    var changed:(()->Void)?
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
        var rows=turn.outputs.map{OutputWindow.Mark(source:source,id:scoped ? turn.id+"#"+$0.id:$0.id,at:$0.at,count:$0.count)}
        if let n=turn.tokens,n>0,turn.state != .cleared {
            rows.append(.init(source:source,id:"turn:"+turn.id,at:turn.at,count:0,total:n))
        }
        if let used=turn.contextUsed,let limit=turn.contextLimit {
            rows.append(.init(source:source,id:turn.id,at:turn.at,count:0,total:used,capacity:limit,contextOnly:true))
        }
        if !rows.isEmpty {accept(rows)}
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
    #endif
    private func accept(_ rows:[OutputWindow.Mark]) {
        let now=Date(),previous=nextExpiry
        var sums=[OutputWindow.Mark]()
        var paint=window.update(rows,now:now)
        for row in rows {
            guard let n=row.total else {continue}
            if let limit=row.capacity,limit>0,n>0,n<=limit,limit<=1_000_000_000,row.at<=now,now.timeIntervalSince(row.at)<1800 {
                let key:OutputWindow.Source=row.source == .harness ? .provider(.deepseek):row.source
                if row.at>(contexts[key]?.at ?? .distantPast) {
                    contexts[key]=(row.at,limit-n,limit)
                    paint=true
                }
            }
            if !row.contextOnly {
                sums.append(.init(source:row.source,id:row.id,at:row.at,count:n))
            }
        }
        if burn.update(sums,now:now) {paint=true}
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
        if paint {changed?()}
    }

    func watch(_ next:Set<Agent>,providers enabled:Set<ProviderID>=[]) {
        guard agents != next || providers != enabled else {return}
        stop()
        agents=next;providers=enabled
        guard !next.isEmpty else {return}
        let generation=revision
        let tail=OutputTail(home:home,agents:next,deep:enabled.contains(.deepseek),since:Date())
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
        if FSEventStreamStart(stream) {self.stream=stream}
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
    }
    private var cursors=[String:Cursor]()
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
        watch(.gemini,".gemini/antigravity/brain")
    }

    func consume(_ files:[String]) {
        let marks=read(files,now:Date())
        if !marks.isEmpty {emit?(marks)}
    }

    func read(_ files:[String],now:Date)->[Mark] {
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
                if folder.hasSuffix("/brain") {
                    let parts=path.dropFirst(folder.count+1).split(separator:"/")
                    guard parts.count==4,UUID(uuidString:String(parts[0])) != nil,
                          parts[1]==".system_generated",parts[2]=="logs",
                          name=="transcript.jsonl" || name=="transcript_full.jsonl" else {continue}
                } else if !TokenIndex.geminiFile(file) {continue}
            }
            guard file.standardizedFileURL.path==path,file.resolvingSymlinksInPath().path==path else {continue}
            let fd=open(path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
            guard fd>=0 else {continue}
            let input=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer {try? input.close()}
            var info=stat()
            guard fstat(fd,&info)==0,info.st_mode & S_IFMT == S_IFREG,info.st_size>0 else {continue}
            let size=UInt64(info.st_size)
            if file.pathExtension=="json" {
                guard size<=2*1024*1024,let blob=try? input.read(upToCount:Int(size)),let data=dict(blob) else {continue}
                for message in (data["messages"] as? [JSON] ?? [data]).suffix(64) {
                    if let sample=gemini(message,file:file,cutoff:baseline,now:now) {result.append(sample)}
                }
                continue
            }
            var cursor=cursors[path] ?? Cursor()
            let cap:UInt64=256*1024
            let prior=cursor.inode==info.st_ino && cursor.offset<=size ? cursor.offset:0
            let start=max(prior,size>cap ? size-cap:0)
            guard start<size,(try? input.seek(toOffset:start)) != nil,
                  let bytes=try? input.read(upToCount:Int(size-start)),let end=bytes.lastIndex(of:10) else {continue}
            let begin=start>prior ? (bytes.firstIndex(of:10) ?? end):0
            for line in bytes[begin..<end].split(separator:10) {
                guard line.count<=256*1024 else {continue}
                let mark:Mark?
                switch agent {
                case .openAI:
                    guard line.count<16384,line.range(of:Self.token) != nil,let data=dict(Data(line)) else {continue}
                    mark=codex(data,file:name,cursor:&cursor,cutoff:cutoff,now:now)
                case .claude:
                    guard line.range(of:Self.output) != nil,let data=dict(Data(line)) else {continue}
                    mark=claude(data,cutoff:baseline,now:now)
                case .gemini:
                    guard let data=dict(Data(line)) else {continue}
                    mark=gemini(data,file:file,cutoff:baseline,now:now)
                }
                if let mark {result.append(mark)}
            }
            cursor.inode=info.st_ino;cursor.offset=start+UInt64(end+1);cursor.seen=now
            cursors[path]=cursor
        }
        if cursors.count>64 {
            cursors=Dictionary(uniqueKeysWithValues:cursors.sorted{$0.value.seen>$1.value.seen}.prefix(64).map{($0.key,$0.value)})
        }
        return result.sorted{$0.at<$1.at}
    }
    private static let token=Data(#""token_count""#.utf8)
    private static let output=Data(#""output_tokens""#.utf8)
    private func codex(_ row:JSON,file:String,cursor:inout Cursor,cutoff:Date,now:Date)->Mark? {
        guard row["type"] as? String=="event_msg",let p=row["payload"] as? JSON,
              p["type"] as? String=="token_count",let info=p["info"] as? JSON,
              let at=unix(row["timestamp"]),at<=now,at>=cursor.last else {return nil}
        let recent=CodexUsage(info["last_token_usage"])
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
        cursor.last=at
        guard at>cutoff,amount>0 || (burn ?? 0)>0 else {return nil}
        return Mark(source:.native(.openAI),id:id,at:at,count:amount,total:burn,
                    capacity:recent?.total==burn ? info["model_context_window"] as? Int:nil)
    }

    private func claude(_ row:JSON,cutoff:Date,now:Date)->Mark? {
        guard let msg=row["message"] as? JSON,let model=(msg["model"] as? String)?.lowercased(),
              let at=unix(row["timestamp"]),at>cutoff,at<=now else {return nil}
        let source:OutputWindow.Source
        if model.hasPrefix("deepseek-"),deep {source = .provider(.deepseek)}
        else if model.hasPrefix("claude-") || model.hasPrefix("anthropic.claude-") ||
                  model.contains(".anthropic.claude-") {source = .native(.claude)}
        else {return nil}
        var log=ClaudeLog()
        log.accept(row)
        guard let call=log.calls.first,let n=call.output,n>0 else {return nil}
        return Mark(source:source,id:call.deep ? ProviderEvent.deepID(call.id):call.id,at:at,count:n,total:call.amount,capacity:(msg["context_window"] ?? row["context_window"]) as? Int)
    }

    private func gemini(_ row:JSON,file:URL,cutoff:Date,now:Date)->Mark? {
        let model=(row["model"] as? String)?.lowercased()
        if file.lastPathComponent.hasPrefix("transcript") {
            guard row["source"] as? String=="MODEL",row["type"] as? String=="PLANNER_RESPONSE",
                  model?.hasPrefix("gemini-")==true,let step=row["step_index"] as? Int,step>=0,
                  let at=unix(row["created_at"]),at>cutoff,at<=now,
                  let n=row["output_tokens"] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),
                  let count=n as? Int,count>0 else {return nil}
            let dir=file.pathComponents.dropLast(3).last ?? ""
            return Mark(source:.native(.gemini),id:"ag:\(dir):\(step)",at:at,count:count,total:(row["input_tokens"] as? Int).flatMap{(0...1_000_000_000).contains($0) ? $0+count:nil},capacity:row["context_window"] as? Int)
        }
        guard model?.hasPrefix("gemini-") ?? (row["type"] as? String=="gemini"),
              row["type"] as? String != "user",row["tokens"] != nil || row["usageMetadata"] != nil,
              let at=unix(row["timestamp"] ?? row["created_at"]),at>cutoff,at<=now,
              let sample=TokenIndex.GeminiSample(row,at:at,headless:false),let n=sample.split?.output,n>0 else {return nil}
        let id=(row["id"] as? String).flatMap{!$0.isEmpty && $0.utf8.count<=256 ? $0:nil}
        return Mark(source:.native(.gemini),id:id ?? String(at.timeIntervalSince1970.bitPattern),at:at,count:n,total:sample.total,capacity:row["context_window"] as? Int)
    }
}
