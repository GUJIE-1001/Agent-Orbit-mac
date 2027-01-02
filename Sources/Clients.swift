import Foundation
import Darwin

// Track offsets rather than polling/decoding whole diagnostic logs.
final class Tail {
    private var offset:UInt64=0
    private var inode:UInt64=0
    private var partial=Data()
    func scan(_ path:String, maxBytes:UInt64, matching:Data?=nil, consume:(String)->Void) {
        guard let attr=try? fm.attributesOfItem(atPath:path),let size=attr[.size] as? UInt64,
              let ino=attr[.systemFileNumber] as? UInt64 else {return}
        if ino != inode || size<offset {offset=0; inode=ino; partial.removeAll()}
        guard size != offset,let f=FileHandle(forReadingAtPath:path) else {return}
        defer {try? f.close()}
        var skip=false
        if size-offset > maxBytes {offset=size-maxBytes;partial.removeAll();skip=true}
        try? f.seek(toOffset:offset)
        while offset<size {
            guard let block=try? f.read(upToCount:Int(min(65536,size-offset))),!block.isEmpty else {break}
            offset+=UInt64(block.count)
            partial.append(block)
            var lo=partial.startIndex
            while let hi=partial[lo...].firstIndex(of:10) {
                if !skip && hi-lo < 8192 && (matching.map{partial[lo..<hi].range(of:$0) != nil} ?? true) {
                    let line=String(decoding:partial[lo..<hi],as:UTF8.self)
                    consume(line)
                }
                lo=hi+1
                skip=false
            }
            partial=Data(partial[lo...])
            if partial.count>8192 {partial.removeAll();skip=true}
        }
    }
}

final class GeminiEvents {
    var count:Int?
    var sample:Date?
    var running=[Job]()
    var events=[ResultEvent]()
    private var confirmed=Set<String>()
    private let fmt:DateFormatter = {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        f.dateFormat="yyyyMMdd-HHmmss.SSS"
        return f
    }()
    func consume(_ line:String) {
        if let m=line.firstRange(of:"Quota info updated, "),
           let n=Int(line[m.upperBound...].prefix(while:\.isNumber)),
           let d=fmt.date(from:String(line.prefix(19))) {
            count=n;sample=d
            return
        }
        guard let idx=line.firstRange(of:"[Stream] ") else {return}
        let msg=line[idx.upperBound...]
        let sent = msg.hasPrefix("SEND#") && msg.contains(": commitRequest")
        let done=msg.contains("isMessageTreeCompleted=true")
        let end=msg.contains("Loop exited")
        guard (sent || done || end),let t=fmt.date(from:String(line.prefix(19))) else {return}
        if sent {
            running.append(Job(id:"gem-"+String(line.prefix(19)),agent:.gemini,title:"",start:t))
            return
        }
        guard let i=msg.firstRange(of:"s]"),msg.hasPrefix("["),
              let duration=Double(msg[..<i.lowerBound].dropFirst()) else {return}
        let target=t.addingTimeInterval(-duration)
        guard let j=running.indices.min(by:{
            abs(running[$0].start.timeIntervalSince(target)) < abs(running[$1].start.timeIntervalSince(target))
        }), abs(running[j].start.timeIntervalSince(target)) < 3 else {return}
        let job=running[j]
        if done {confirmed.insert(job.id)}
        if end {
            running.remove(at:j)
            let complete=confirmed.remove(job.id) != nil
            let status:End = msg.contains("cancelled") ? .stop :
                (msg.contains("normally") ? (complete ? .done:.unknown):.fail)
            events.append(ResultEvent(job:job,end:status,at:t))
        }
    }
    func expire() {
        running.removeAll{ -$0.start.timeIntervalSinceNow > 7200 }
        confirmed.formIntersection(running.map(\.id))
    }
}

final class ClientLogs {
    private let gemDir:String,chatDir:String,claudeDir:String
    init(root:String=home) {
        gemDir=root+"/Library/Caches/com.google.GeminiMacOS/Logs"
        chatDir=root+"/Library/Logs/com.openai.codex"
        claudeDir=root+"/Library/Application Support/Claude"
    }
    private var claudeFile:String {claudeDir+"/plan-usage-history.json"}
    private var claudeTime:Date?
    private var claudeQuota:Quota?
    private var lastClaude:Date?
    private var readings=[ClaudeReading]()
    private let gem=GeminiEvents()
    private var tails=[String:Tail]()
    private var conversations=[String:Job]()
    private(set) var watches=[String]()
    private(set) var events=[ResultEvent]()
    private var historySeed=[ResultEvent]()
    func takeHistory()->[ResultEvent] {
        defer {historySeed.removeAll()}
        return historySeed
    }
    private var ready=false
    private func scan(_ path:String,limit:UInt64,handler:(String)->Void) {
        let tail=tails[path] ?? Tail()
        tails[path]=tail
        watches.append(path)
        tail.scan(path,maxBytes:limit,consume:handler)
    }
    private func readClaude() {
        guard let attributes=try? fm.attributesOfItem(atPath:claudeFile) else {
            claudeQuota=nil;lastClaude=nil;claudeTime=nil;readings=[]
            return
        }
        guard let stamp=attributes[.modificationDate] as? Date,stamp != claudeTime,
              (attributes[.size] as? Int ?? Int.max)<8388608,
              let data=try? Data(contentsOf:URL(fileURLWithPath:claudeFile),options:.mappedIfSafe),
              let samples=dict(data)?["samples"] as? [JSON] else {return}
        claudeTime=stamp
        lastClaude=samples.last.flatMap{unix($0["t"])}
        claudeQuota=nil
        readings=[]
        if let date=lastClaude,let sample=samples.last {
            let usage=sample["u"] as? JSON ?? [:]
            claudeQuota=Quota.parse(usage,date:date,claude:true)
            if let last=ClaudeReading(sample),last.reset>Date() {
                let org=sample["org"] as? String
                readings.append(last)
                for item in samples.dropLast().reversed() {
                    guard item["org"] as? String == org else {break}
                    guard let point=ClaudeReading(item,scope:last.scope) else {continue}
                    guard abs(point.reset.timeIntervalSince(last.reset))<180 else {break}
                    readings.append(point)
                    // Only recently finished replies can still be attributed.
                    if last.at.timeIntervalSince(point.at)>7200 {break}
                }
                readings.reverse()
            }
            if claudeQuota?.plan==nil,let plan=Quota.subscription(usage,claude:true) ?? Quota.subscription(sample,claude:true) {
                if claudeQuota==nil {claudeQuota=Quota(date:date)}
                claudeQuota?.plan=plan
            }
            claudeQuota?.personalTier=Quota.personalTier([usage,sample],claude:true)
        }
    }
    private func chat(_ line:String) {
        guard line.contains("chatgpt_conversation_refetch_completed"),
              let r=line.firstRange(of:" conversationId="),
              let d=unix(String(line.prefix(24))),abs(d.timeIntervalSinceNow)<7200 else {return}
        let key=String(line[r.upperBound...].prefix(while:{$0 != " "}))
        guard !key.isEmpty,key != "null" else {return}
        if line.contains("statusAfter=streaming") || line.contains("statusAfter=active") {
            if conversations[key]==nil {
                conversations[key]=Job(id:"gpt"+key+String(d.timeIntervalSince1970),agent:.openAI,title:"",start:d,uncertain:true)
            }
        } else if line.contains("statusAfter=idle"),let j=conversations.removeValue(forKey:key) {
            events.append(ResultEvent(job:j,end:.unknown,at:d))
        }
    }
    // Only on startup, recover reply times for the open quota interval.
    // These older streams never feed the live task queue or notifications.
    private func previousChats(_ files:[String],since:Date)->[ResultEvent] {
        let marker=Data("[Stream] ".utf8)
        var past=[ResultEvent]()
        for name in files.sorted().dropLast().suffix(6) {
            let path=gemDir+"/"+name
            guard let attrs=try? fm.attributesOfItem(atPath:path),attrs[.type] as? FileAttributeType == .typeRegular,
                  let stamp=attrs[.modificationDate] as? Date,stamp>since else {continue}
            let stream=GeminiEvents()
            Tail().scan(path,maxBytes:4*1024*1024,matching:marker){stream.consume($0)}
            past+=stream.events.filter{$0.at>since}
        }
        return past
    }
    func update(_ out: inout Snapshot,chatSince:Date?=nil) {
        events.removeAll(keepingCapacity:true)
        watches=[gemDir,claudeFile,claudeDir]
        readClaude()
        out.claude=claudeQuota
        out.claudeSample=lastClaude
        out.claudeReadings=readings
        let logs=(try? fm.contentsOfDirectory(atPath:gemDir))?.filter{$0.hasPrefix("diagnostic") && $0.hasSuffix(".log")} ?? []
        if let file=logs.max() {
            if !ready,let chatSince {historySeed=previousChats(logs,since:chatSince)}
            scan(gemDir+"/"+file,limit:ready ? 1024*1024:4*1024*1024){[gem] in gem.consume($0)}
            out.geminiAvailable=true
        }
        gem.expire()
        events+=gem.events
        gem.events.removeAll(keepingCapacity:true)
        out.geminiSample=gem.sample
        out.geminiCount=gem.count
        let c=Calendar.current.dateComponents([.year,.month,.day],from:Date())
        let dir=chatDir+String(format:"/%04d/%02d/%02d",c.year!,c.month!,c.day!)
        watches.append(dir)
        let files=(try? fm.contentsOfDirectory(atPath:dir))?.filter{$0.contains("-t0-") && $0.hasSuffix(".log")} ?? []
        for file in files.sorted().suffix(6) {
            scan(dir+"/"+file,limit:65536){[unowned self] in chat($0)}
        }
        out.cgLog = !files.isEmpty
        conversations=conversations.filter{-($0.value.start.timeIntervalSinceNow)<7200}
        out.jobs+=gem.running+Array(conversations.values)
        tails=tails.filter{watches.contains($0.key)}
        if !ready {historySeed+=events}
        events.removeAll{ !ready || abs($0.at.timeIntervalSinceNow)>90 }
        ready=true
    }
}

// One serial queue for readers. An event burst schedules a single bounded scan.
final class Monitor {
    private let q=DispatchQueue(label:"local.island.changes",qos:.utility)
    private var sources=[String:DispatchSourceFileSystemObject]()
    private var changedLogs=Set<String>()
    var changedRollouts:(([String])->Void)?
    private var pending=false
    private var last:Snapshot?
    private let codex=CodexReader()
    private let clients=ClientLogs()
    private var live:Quota?
    private var refreshing=false
    var callback:((Snapshot,[ResultEvent])->Void)?
    var chatSince:Date?
    var history:(([ResultEvent])->Void)?
    var liveDone:((Bool)->Void)?
    func refresh() {q.async {self.readAll(force:true)}}
    func requestLive() {
        q.async {
            guard !self.refreshing else {return}
            self.refreshing=true
            LiveQuery.queue.async {
                let x=LiveQuery.run()
                self.q.async {
                    if let x=x {self.live=x}
                    self.refreshing=false
                    self.readAll(force:true)
                    DispatchQueue.main.async {self.liveDone?(x != nil)}
                }
            }
        }
    }
    private func change() {
        if pending {return}
        pending=true
        q.asyncAfter(deadline:.now()+1.25) {
            self.pending=false
            self.readAll(force:false)
        }
    }
    private func readAll(force:Bool) {
        autoreleasepool {
            var out=Snapshot()
            out.codex=codex.update()
            if let x=live, x.date > out.codex?.date ?? .distantPast {out.codex=x}
            out.sqlAvailable=codex.available
            out.jobs=codex.current
            clients.update(&out,chatSince:chatSince)
            out.jobs.sort{$0.start<$1.start}
            let events=codex.events+clients.events
            watch(Set(codex.watches+clients.watches))
            if !changedLogs.isEmpty {
                let logs=Array(changedLogs)
                changedLogs.removeAll(keepingCapacity:true)
                DispatchQueue.main.async {self.changedRollouts?(logs)}
            }
            if last==nil {
                let previous=codex.historySeed+clients.takeHistory()
                DispatchQueue.main.async {self.history?(previous)}
            }
            if force || last != out || !events.isEmpty {
                last=out
                let snap=out
                DispatchQueue.main.async {self.callback?(snap,events)}
            }
        }
    }
    private func watch(_ files:Set<String>) {
        for key in Array(sources.keys) where !files.contains(key) {
            sources.removeValue(forKey:key)?.cancel()
        }
        for file in files where sources[file]==nil {
            let fd=open(file,O_EVTONLY|O_CLOEXEC)
            guard fd>=0 else {continue}
            let rollout=file.hasSuffix(".jsonl") && file.hasPrefix(codex.base+"sessions/")
            if rollout {changedLogs.insert(file)}
            let source=DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.extend,.write,.rename,.delete,.revoke],queue:q)
            source.setCancelHandler{close(fd)}
            source.setEventHandler{[weak self] in
                guard let self=self,let event=self.sources[file]?.data else {return}
                if rollout {self.changedLogs.insert(file)}
                if !event.intersection([.rename,.delete,.revoke]).isEmpty {
                    self.sources.removeValue(forKey:file)?.cancel()
                }
                self.change()
            }
            sources[file]=source
            source.resume()
        }
    }
}
