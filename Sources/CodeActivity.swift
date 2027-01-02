import Foundation
import CoreServices
import Darwin

// Lightweight PID-level registry for live Claude Code CLI / IDE processes
// written to ~/.claude/sessions/<pid>.json. Never retains private paths.
struct ClaudeProcessSession:Equatable {
    let pid:pid_t
    let sessionID:String
    let startedAt:Date?
    let entrypoint:String?
}

enum ClaudeSessionTracker {
    static func isProcessAlive(_ pid:pid_t,startedAt:Date?=nil)->Bool {
        guard pid>1 else {return false}
        if kill(pid,0) != 0 && errno != EPERM {return false}
        guard let startedAt else {return true}
        var mib:[Int32]=[CTL_KERN,KERN_PROC,KERN_PROC_PID,pid]
        var info=kinfo_proc()
        var size=MemoryLayout<kinfo_proc>.size
        if sysctl(&mib,UInt32(mib.count),&info,&size,nil,0)==0 && size==MemoryLayout<kinfo_proc>.size {
            let born=Double(info.kp_proc.p_starttime.tv_sec)+Double(info.kp_proc.p_starttime.tv_usec)/1_000_000
            // Reject a recycled PID whose process started well after the session file.
            if born>0 && born>startedAt.timeIntervalSince1970+60 {return false}
        }
        return true
    }

    static func parse(_ data:Data,filenamePID:pid_t)->ClaudeProcessSession? {
        guard !data.isEmpty,data.count<=32*1024 else {return nil}
        let decoded:JSON?
        if let direct=dict(data) {
            decoded=direct
        } else if let end=data.lastIndex(of:125) {
            // Claude Code occasionally rewrites shorter JSON without truncating trailing bytes.
            decoded=dict(Data(data[...end]))
        } else {decoded=nil}
        guard let obj=decoded,let sid=(obj["sessionId"] ?? obj["session_id"]) as? String,
              !sid.isEmpty,sid.utf8.count<=128 else {return nil}
        let pidValue=(obj["pid"] as? NSNumber).flatMap{CFGetTypeID($0) != CFBooleanGetTypeID() ? pid_t($0.int32Value):nil} ?? filenamePID
        guard pidValue>1 else {return nil}
        let started=unix(obj["startedAt"] ?? obj["started_at"])
        let entry=(obj["entrypoint"] ?? obj["kind"]) as? String
        let cleanEntry=entry.flatMap{!$0.isEmpty && $0.utf8.count<=48 ? $0:nil}
        return ClaudeProcessSession(pid:pidValue,sessionID:sid,startedAt:started,entrypoint:cleanEntry)
    }

    static func scan(home:URL,liveness:(pid_t,Date?)->Bool=isProcessAlive)->[ClaudeProcessSession] {
        let dir=home.appendingPathComponent(".claude/sessions",isDirectory:true)
        var st=stat()
        guard lstat(dir.path,&st)==0,st.st_mode & S_IFMT == S_IFDIR,
              dir.resolvingSymlinksInPath().path==dir.standardizedFileURL.path,
              let entries=try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles]) else {return []}
        var alive=[ClaudeProcessSession]()
        for file in entries.prefix(64) where file.pathExtension=="json" {
            guard let pid=pid_t(file.deletingPathExtension().lastPathComponent),pid>1 else {continue}
            let fd=open(file.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
            guard fd>=0 else {continue}
            let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer {try? handle.close()}
            var fst=stat()
            guard fstat(fd,&fst)==0,fst.st_mode & S_IFMT == S_IFREG,fst.st_size>0,fst.st_size<=32*1024,
                  let data=try? handle.read(upToCount:Int(fst.st_size)),
                  let session=parse(data,filenamePID:pid),
                  liveness(session.pid,session.startedAt) else {continue}
            alive.append(session)
        }
        return alive.sorted{$0.pid<$1.pid}
    }
}

// Observe only the client-owned session directories. No timer walks folders.
// The projection stores opaque turn keys and counters, never prompt contents.
final class CodeActivity {
    struct Update:Equatable {
        var job:Job,at:Date
        var end:End?
        var total:Int?
        var detail:TaskBreakdown?
        var sessionID:String?=nil
    }
    private var rows=[String:Update]()
    private var enabled=Set<Agent>()
    private let queue=DispatchQueue(label:"local.orbit.code-turns",qos:.utility)
    private var stream:FSEventStreamRef?
    private var revision=0
    private var expiry:Timer?
    private var homeDir=fm.homeDirectoryForCurrentUser
    private var trackedClaudeSessions=Set<String>()
    private(set) var claudeSessions=[ClaudeProcessSession]()
    var changed:(([ResultEvent])->Void)?
    var sessionsChanged:(([ClaudeProcessSession])->Void)?
    var jobs:[Job] {rows.values.compactMap{$0.end==nil ? $0.job:nil}.sorted{$0.start<$1.start}}
    func tokens(_ job:Job)->Int? {rows[job.id]?.total}
    func detail(_ job:Job)->TaskBreakdown? {rows[job.id]?.detail}

    // Indexed history and the event stream use the same local keys. While a
    // session is working, earlier model calls cannot create a finished row.
    func merged(_ history:[ResultEvent])->[ResultEvent] {
        var seen=Set(rows.keys)
        var finished=rows.values.compactMap{row in row.end.map{ResultEvent(job:row.job,end:$0,at:row.at)}}
        finished.append(contentsOf:history.filter{seen.insert($0.job.id).inserted})
        return Array(finished.sorted{$0.at==$1.at ? $0.job.id<$1.job.id:$0.at>$1.at}.prefix(32))
    }
    func apply(_ batch:[Update],now:Date) {
        var ended=[ResultEvent](),dirty=false
        for row in batch {
            let key=row.job.id,prior=rows[key]
            if let prior {
                guard prior != row,prior.at<=row.at,prior.end==nil || prior.end==row.end else {continue}
            }
            if let end=row.end,prior?.end==nil {ended.append(.init(job:row.job,end:end,at:row.at))}
            rows[key]=row
            dirty=true
        }
        let count=rows.count
        rows=rows.filter{$0.value.end != nil || now.timeIntervalSince($0.value.at)<7200}
        if rows.count>64 {
            for item in rows.values.sorted(by:{$0.at>$1.at}).dropFirst(64) {rows.removeValue(forKey:item.job.id)}
        }
        guard dirty || count != rows.count else {return}
        scheduleExpiry()
        changed?(ended)
    }

    private func scheduleExpiry() {
        expiry?.invalidate()
        expiry=nil
        if let first=rows.values.filter({$0.end==nil}).map(\.at).min() {
            let timer=Timer(fire:first.addingTimeInterval(7200),interval:0,repeats:false){[weak self] _ in self?.apply([],now:Date())}
            timer.tolerance=10
            RunLoop.main.add(timer,forMode:.common)
            expiry=timer
        }
    }

    func applyClaudeSessions(_ live:[ClaudeProcessSession],now:Date=Date()) {
        let aliveIDs=Set(live.map(\.sessionID))
        trackedClaudeSessions.formUnion(aliveIDs)
        let sessionsUpdated=live != claudeSessions
        claudeSessions=live
        // Only retire a stuck Claude Code turn if its owning PID was observed
        // alive via ~/.claude/sessions/<pid>.json and has since exited.
        var retired=false
        for (key,var row) in rows where row.end==nil && row.job.isClaudeCode {
            guard let sid=row.sessionID,trackedClaudeSessions.contains(sid),!aliveIDs.contains(sid),
                  now.timeIntervalSince(row.at)>=15 else {continue}
            row.end = .stop
            row.at=now
            row.job.questionID=nil
            rows[key]=row
            retired=true
        }
        trackedClaudeSessions.formIntersection(aliveIDs.union(Set(rows.values.compactMap{$0.end==nil ? $0.sessionID:nil})))
        if retired {
            scheduleExpiry()
            changed?([])
        }
        if sessionsUpdated {sessionsChanged?(live)}
    }

    func refreshClaudeSessions() {
        guard enabled.contains(.claude) else {return}
        let generation=revision,dir=homeDir
        queue.async { [weak self] in
            let live=ClaudeSessionTracker.scan(home:dir)
            DispatchQueue.main.async {
                guard let self,self.revision==generation else {return}
                self.applyClaudeSessions(live)
            }
        }
    }

    func watch(_ native:Set<Agent>,home:URL=fm.homeDirectoryForCurrentUser) {
        let agents=native.intersection([.claude,.antigravity,.gemini])
        guard agents != enabled || home != homeDir else {return}
        stop()
        homeDir=home
        rows=rows.filter{agents.contains($0.value.job.agent)}
        scheduleExpiry()
        guard !agents.isEmpty else {return}
        let generation=revision
        let reader=CodeActivityReader(home:home,agents:agents,since:Date())
        reader.emit={ [weak self] batch in
            DispatchQueue.main.async {
                guard let self,self.revision==generation else {return}
                self.apply(batch,now:Date())
            }
        }
        reader.claudeSessionsEmit={ [weak self] live in
            DispatchQueue.main.async {
                guard let self,self.revision==generation else {return}
                self.applyClaudeSessions(live)
            }
        }
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(reader).toOpaque(),
            retain:{ ptr in
                _=Unmanaged<CodeActivityReader>.fromOpaque(ptr!).retain()
                return ptr
            },release:{ ptr in Unmanaged<CodeActivityReader>.fromOpaque(ptr!).release() },copyDescription:nil)
        let flags=FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents|kFSEventStreamCreateFlagUseCFTypes)
        guard let stream=FSEventStreamCreate(nil,{ _,context,count,paths,_,_ in
            guard let context else {return}
            let reader=Unmanaged<CodeActivityReader>.fromOpaque(context).takeUnretainedValue()
            let changed=Unmanaged<NSArray>.fromOpaque(paths).takeUnretainedValue()
            guard changed.count==count,let list=changed as? [String] else {return}
            autoreleasepool {reader.process(list,now:Date())}
        },&context,reader.folders as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.8,flags) else {return}
        FSEventStreamSetDispatchQueue(stream,queue)
        if FSEventStreamStart(stream) {
            self.stream=stream;enabled=agents
            if agents.contains(.claude) {refreshClaudeSessions()}
        }
        else {FSEventStreamInvalidate(stream);FSEventStreamRelease(stream)}
    }
    func stop() {
        revision+=1
        enabled.removeAll()
        trackedClaudeSessions.removeAll()
        if !claudeSessions.isEmpty {
            claudeSessions.removeAll()
            sessionsChanged?([])
        }
        expiry?.invalidate();expiry=nil
        if let stream {
            FSEventStreamStop(stream);FSEventStreamInvalidate(stream);FSEventStreamRelease(stream)
            self.stream=nil
        }
    }
    deinit {stop()}
}

final class CodeActivityReader {
    typealias Update=CodeActivity.Update
    let folders:[String]
    private let home:URL,gravityRoots:[String],geminiTmp:String,claudeSessionsDir:String,since:Date
    private var files=[String:Cursor]()
    private var statuses=[String:DatabaseTurns.GravityStatus]()
    var emit:(([Update])->Void)?
    var claudeSessionsEmit:(([ClaudeProcessSession])->Void)?
    init(home:URL,agents:Set<Agent>,since:Date) {
        self.home=home
        self.since=since
        gravityRoots=[
            home.appendingPathComponent(".gemini/antigravity").path,
            home.appendingPathComponent(".gemini/antigravity-ide").path
        ]
        geminiTmp=home.appendingPathComponent(".gemini/tmp").path
        claudeSessionsDir=home.appendingPathComponent(".claude/sessions").path
        var roots=[String]()
        if agents.contains(.claude) {
            for folder in [".claude/projects",".claude/transcripts",".claude/sessions",
                           "Library/Application Support/Claude/local-agent-mode-sessions",
                           "Library/Application Support/Claude/claude-code-sessions"] {
                roots.append(home.appendingPathComponent(folder).path)
            }
        }
        if agents.contains(.antigravity) {roots.append(contentsOf:gravityRoots)}
        if agents.contains(.gemini) {roots.append(geminiTmp)}
        folders=roots
    }
    private final class Cursor {
        var key:String,offset:UInt64=0,seen=Date.distantPast
        var current:Update?
        var claude=ClaudeLog()
        var steps=[Int:ProviderEvent]()
        var children=Set<String>()
        init(_ key:String) {self.key=key}
    }

    // Rewritten steps and streaming response snapshots replace prior readings.
    // Trailing partial records are retried on the next file update.
    func process(_ updates:[String],now:Date) {
        let cutoff=max(since,now.addingTimeInterval(-90))
        var paths=Set<String>(),batch=[String:Update](),changedCatalogs=Set<String>(),sessionsChanged=false
        for path in Set(updates) {
            if path==claudeSessionsDir || path.hasPrefix(claudeSessionsDir+"/") {
                sessionsChanged=true
                continue
            }
            guard let folder=folders.first(where:{path.hasPrefix($0+"/")}) else {continue}
            if gravityRoots.contains(folder) {
                let catalog=folder+"/conversation_summaries.db"
                if [catalog,catalog+"-wal",catalog+"-journal"].contains(path) {
                    changedCatalogs.insert(folder)
                } else {
                    let p=path.dropFirst(folder.count+1).split(separator:"/")
                    guard p.count==5,p[0]=="brain",UUID(uuidString:String(p[1])) != nil,
                          p[2]==".system_generated",p[3]=="logs",
                          p[4]=="transcript.jsonl" || p[4]=="transcript_full.jsonl",
                          let file=transcript(String(p[1]),in:folder) else {continue}
                    paths.insert(file)
                }
            } else if folder==geminiTmp {
                let url=URL(fileURLWithPath:path)
                guard TokenIndex.geminiFile(url) else {continue}
                paths.insert(path)
            } else {
                let p=path.dropFirst(folder.count+1).split(separator:"/")
                guard path.hasSuffix(".jsonl"),p.count<=14,!p.contains("subagents"),
                      p.last?.hasPrefix("agent-") != true,!p.contains(".."),
                      !folder.contains("/Application Support/") || path.contains("/.claude/projects/") ||
                      path.contains("/.claude/transcripts/") else {continue}
                paths.insert(path)
            }
        }
        // SQLite can report the same commit on both the database and WAL.
        // A transcript can also arrive first, with no companion WAL event.
        for gRoot in gravityRoots where changedCatalogs.contains(gRoot) || paths.contains(where:{$0.hasPrefix(gRoot+"/")}) {
            let catalog=gRoot+"/conversation_summaries.db"
            for row in DatabaseTurns.gravity(URL(fileURLWithPath:catalog),since:cutoff,now:now) {
                guard row.start>since || statuses[row.session] != nil else {continue}
                statuses[row.session]=row
                if changedCatalogs.contains(gRoot),let file=transcript(row.session,in:gRoot) {paths.insert(file)}
            }
        }
        for path in paths {
            autoreleasepool {
                let file=URL(fileURLWithPath:path)
                guard file.standardizedFileURL.path==path,file.resolvingSymlinksInPath().path==path,
                      let attr=try? fm.attributesOfItem(atPath:path),attr[.type] as? FileAttributeType == .typeRegular,
                      let inode=attr[.systemFileNumber] as? UInt64,let birth=attr[.creationDate] as? Date else {return}
                let fd=open(path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
                guard fd>=0 else {return}
                defer {close(fd)}
                var st=stat()
                guard fstat(fd,&st)==0,st.st_mode & S_IFMT == S_IFREG,st.st_ino==inode,st.st_size>0 else {return}
                let size=UInt64(st.st_size),key="\(inode)-\(birth.timeIntervalSince1970)"
                var cursor=files[path].flatMap{$0.key==key && $0.offset<=size ? $0:nil} ?? Cursor(key)
                let before=cursor.current
                let session=gravityRoots.contains(where:{path.hasPrefix($0+"/")}) ? file.pathComponents.dropLast(3).last:nil
                let isGeminiCLI=path.hasPrefix(geminiTmp+"/")
                if isGeminiCLI && file.pathExtension=="json" {
                    let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:false)
                    if size<=4*1024*1024,let blob=try? handle.read(upToCount:Int(size)),
                       let obj=dict(blob),let msgs=obj["messages"] as? [JSON] {
                        for row in msgs.suffix(64) {
                            geminiCLI(row,cursor,stem:file.deletingPathExtension().lastPathComponent,now:now)
                        }
                    }
                    cursor.offset=size
                } else if size>cursor.offset {
                    let cap:UInt64=1024*1024
                    let start=max(cursor.offset,size>cap ? size-cap:0)
                    let clipped=start>cursor.offset
                    if clipped {cursor=Cursor(key)}
                    let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:false)
                    guard (try? handle.seek(toOffset:start)) != nil,let data=try? handle.read(upToCount:Int(size-start)),
                          let end=data.lastIndex(of:10) else {return}
                    let begin=clipped ? (data.firstIndex(of:10) ?? end):0
                    for line in data[begin..<end].split(separator:10) {
                        guard line.count<=512*1024,let row=dict(Data(line)) else {continue}
                        let previous=cursor.current
                        if let session {planet(row,cursor,session:session,now:now)}
                        else if isGeminiCLI {geminiCLI(row,cursor,stem:file.deletingPathExtension().lastPathComponent,now:now)}
                        else {code(row,cursor,sessionID:file.deletingPathExtension().lastPathComponent,now:now)}
                        if let previous,previous.at>since,cursor.current?.job.id != previous.job.id {
                            var done=previous
                            if done.end==nil {done.end = .stop;done.at=cursor.current?.job.start ?? now}
                            if done.at>cutoff {batch[done.job.id]=done}
                        }
                    }
                    cursor.offset=start+UInt64(end+1)
                }
                if let session,let status=statuses[session],var value=cursor.current,
                   abs(status.start.timeIntervalSince(value.job.start))<2 {
                    if status.done && status.at>=value.at {
                        value.end=value.end ?? .done
                        value.at=status.at
                    } else if !status.done && value.end == .done {value.end=nil}
                    cursor.current=value
                }
                cursor.seen=now
                files[path]=cursor
                if let update=cursor.current,update.at>cutoff,update != before {batch[update.job.id]=update}
            }
        }
        if files.count>16 {
            for path in files.keys.sorted(by:{files[$0]!.seen>files[$1]!.seen}).dropFirst(16) {files[path]=nil}
        }
        statuses=statuses.filter{now.timeIntervalSince($0.value.at)<7200}
        if sessionsChanged {claudeSessionsEmit?(ClaudeSessionTracker.scan(home:home))}
        if !batch.isEmpty {emit?(batch.values.sorted{$0.at<$1.at})}
    }
    private func transcript(_ id:String,in root:String)->String? {
        let logs=root+"/brain/"+id+"/.system_generated/logs/"
        for name in ["transcript.jsonl","transcript_full.jsonl"] where fm.fileExists(atPath:logs+name) {return logs+name}
        return nil
    }
    private func code(_ row:JSON,_ cursor:Cursor,sessionID:String,now:Date) {
        guard row["isSidechain"] as? Bool != true,row["isMeta"] as? Bool != true,
              row["isCompactSummary"] as? Bool != true,let kind=row["type"] as? String,
              let at=unix(row["timestamp"]),at.timeIntervalSince1970>946684800,at.timeIntervalSince(now)<=2 else {return}
        let message=row["message"] as? JSON ?? [:],content=message["content"]
        let blocks=content as? [JSON] ?? []
        if kind=="user" {
            if row["toolUseResult"] != nil || blocks.contains(where:{$0["type"] as? String=="tool_result"}) {
                if let pending=cursor.current?.job.questionID,blocks.contains(where:{$0["tool_use_id"] as? String==pending}) {
                    cursor.current?.job.questionID=nil
                    cursor.current?.at=at
                }
                return
            }
            guard let text=content as? String ?? blocks.first(where:{$0["type"] as? String=="text"})?["text"] as? String else {return}
            let head=text.prefix(80).trimmingCharacters(in:.whitespacesAndNewlines)
            guard !head.isEmpty,!head.hasPrefix("<local-command-"),!head.hasPrefix("<command-name>"),
                  !head.hasPrefix("<system-reminder"),!head.hasPrefix("<task-notification") else {return}
            if head.hasPrefix("[Request interrupted by user") {
                if cursor.current?.end==nil {cursor.current?.end = .stop;cursor.current?.at=at}
                return
            }
            let key="cc:Claude-\(cursor.key):\(at.timeIntervalSince1970)"
            guard cursor.current?.job.id != key else {return}
            cursor.claude=ClaudeLog(start:at)
            cursor.children.removeAll()
            cursor.current=Update(job:Job(id:key,agent:.claude,title:"",start:at),at:at,sessionID:sessionID)
            return
        }
        guard var value=cursor.current,at>=value.job.start else {return}
        if kind=="system",row["subtype"] as? String=="turn_duration",value.end==nil {
            value.end = .done
        } else if kind=="assistant" {
            cursor.claude.accept(row)
            for block in blocks where block["type"] as? String=="tool_use" {
                guard let tool=block["name"] as? String,let id=block["id"] as? String,id.utf8.count<=256 else {continue}
                if tool=="AskUserQuestion" {value.job.questionID=id}
                if ["Task","Agent"].contains(tool) {cursor.children.insert(id)}
            }
            switch message["stop_reason"] as? String {
            case "end_turn","stop_sequence":value.end = .done
            case "max_tokens","refusal","model_context_window_exceeded","error":value.end = .fail
            case "cancelled","aborted":value.end = .stop
            default:break
            }
            if row["isApiErrorMessage"] as? Bool==true {value.end = .fail}
        } else {return}
        // Cold tails can contain many old turns. Merge their snapshots, but
        // only project counters when a new event needs them.
        if at>since {
            let calls=cursor.claude.calls
            if !calls.isEmpty {
                let samples=calls.map { call in
                    ProviderEvent(id:call.id,date:call.at,total:call.amount,input:call.split?.input,output:call.split?.output,
                                  hit:call.cache?.hit,miss:call.cache?.miss)
                }
                value.total=calls.reduce(0){$0+$1.amount}
                value.detail=TaskBreakdown.summary(samples,total:value.total,children:cursor.children.count)
            }
        }
        if value.end != nil {value.job.questionID=nil}
        value.at=max(value.at,at)
        cursor.current=value
    }

    private func geminiCLI(_ row:JSON,_ cursor:Cursor,stem:String,now:Date) {
        guard let at=unix(row["timestamp"] ?? row["created_at"]),at.timeIntervalSince1970>946684800,
              at.timeIntervalSince(now)<=2 else {return}
        let kind=row["type"] as? String
        if kind=="user" {
            let key="gcli:\(stem):\(at.timeIntervalSince1970)"
            if cursor.current?.job.id==key {return}
            cursor.current=Update(job:Job(id:key,agent:.gemini,title:"",start:at),at:at)
            return
        }
        guard kind=="gemini" || (row["model"] as? String)?.lowercased().hasPrefix("gemini-")==true,
              row["tokens"] != nil || row["usageMetadata"] != nil,
              let sample=TokenIndex.GeminiSample(row,at:at,headless:false) else {return}
        var value=cursor.current ?? Update(job:Job(id:"gcli:\(stem):\(at.timeIntervalSince1970)",agent:.gemini,title:"",start:at),at:at)
        guard at>=value.job.start else {return}
        value.total=(value.total ?? 0)+sample.total
        value.at=max(value.at,at)
        value.end = .done
        cursor.current=value
    }

    private func planet(_ row:JSON,_ cursor:Cursor,session:String,now:Date) {
        guard let kind=row["type"] as? String,let step=row["step_index"] as? Int,step>=0,
              let at=unix(row["created_at"]),at.timeIntervalSince(now)<=2 else {return}
        if kind=="USER_INPUT" {
            let key="ag:\(session):\(step)"
            if cursor.current?.job.id==key {return}
            cursor.current=Update(job:Job(id:key,agent:.antigravity,title:"",start:at),at:at)
            cursor.steps.removeAll();cursor.children.removeAll()
            return
        }
        guard var value=cursor.current,at>=value.job.start else {return}
        let status=row["status"] as? String
        switch kind {
        case "PLANNER_RESPONSE":
            guard row["source"] as? String=="MODEL" || row["source"]==nil else {return}
            if let model=row["model"] as? String,!model.isEmpty,
               let sample=Self.gravityEvent(row,step:step,at:at) {
                cursor.steps[step]=sample
                value.total=cursor.steps.values.reduce(0){$0+$1.total}
                value.detail=TaskBreakdown.summary(cursor.steps.values,total:value.total,children:cursor.children.count)
            }
            // Tool-bearing planner responses are intermediate, even when the
            // model call itself has status DONE.
            let tools=(row["tool_calls"] as? [JSON]) ?? (row["toolCalls"] as? [JSON]) ?? []
            let waiting=tools.first{($0["name"] as? String)=="ask_user_question"}
            value.job.questionID=waiting?["id"] as? String
            switch status {
            case "ERROR","FAILED":value.end = .fail
            case "CANCELED","CANCELLED":value.end = .stop
            case "DONE","COMPLETED":value.end=tools.isEmpty && row["tool_call"]==nil ? .done:nil
            default:value.end=nil
            }
        case "TASK_CANCELLED","CANCELLED":value.end = .stop
        case "TASK_ERROR","ERROR":value.end = .fail
        case "TASK_COMPLETE":value.end = .done
        case "TOOL_CALL","TOOL_RESULT","RUN_COMMAND","SUBAGENT":
            value.end=nil
            if kind=="SUBAGENT" {cursor.children.insert(String(step))}
            if kind=="TOOL_RESULT" {value.job.questionID=nil}
        default:return
        }
        value.at=max(at,value.at)
        cursor.current=value
    }

    static func gravityEvent(_ row:JSON,step:Int,at:Date)->ProviderEvent? {
        guard let (input,output,hit)=NativeSplit.gravityCounts(row) else {return nil}
        return ProviderEvent(id:String(step),date:at,total:input+output,input:input,output:output,
                             hit:hit,miss:hit.map{input-$0})
    }
}

// Lazily project an individual native turn. Count only matching records and
// require its final amount to agree with the ledger before showing a split.
enum TaskProjection {
    static func group(_ sources:[(URL,Int)],job:Job,total:Int?,cancelled:()->Bool={false},
                      sessionURL:URL?=nil,observe:((Data)->Void)?=nil)->TaskBreakdown? {
        guard let first=sources.first,!cancelled() else {return nil}
        if job.agent != .openAI {return read(first.0,job:job,total:total,cancelled:cancelled,observe:observe)}
        guard let total,total>0,sources.count<=128 else {return nil}
        var seen=Set<URL>(),sum=0,rows=[TaskBreakdown]()
        for (file,value) in sources {
            guard seen.insert(file.standardizedFileURL).inserted else {continue}
            guard !cancelled(),value>0,value<=total-sum,
                  let row=read(file,job:job,total:value,cancelled:cancelled,observe:file==sessionURL ? observe:nil) else {return nil}
            rows.append(row)
            sum+=value
        }
        guard sum==total else {return nil}
        func combine(_ key:KeyPath<TaskBreakdown,Int?>)->Int? {
            let values=rows.compactMap{$0[keyPath:key]}
            return values.count==rows.count ? values.reduce(0,+):nil
        }
        // An agent may receive multiple follow-ups. Count each recorded
        // child session once when the parent filename identifies the root.
        let root=job.threadID.map{$0.uuidString.lowercased()+".jsonl"}
        let related=root.map{suffix in seen.filter{!$0.lastPathComponent.lowercased().hasSuffix(suffix)}.count}
        let children=(related ?? 0)>0 ? related:combine(\.children)
        return TaskBreakdown(input:combine(\.input),output:combine(\.output),hit:combine(\.hit),
                             miss:combine(\.miss),calls:combine(\.calls),children:children)
    }

    static func read(_ file:URL,job:Job,total:Int?,cancelled:()->Bool={false},
                     observe:((Data)->Void)?=nil)->TaskBreakdown? {
        guard file.isFileURL,file.pathExtension=="jsonl",file.standardizedFileURL.path==file.resolvingSymlinksInPath().path else {return nil}
        let fd=open(file.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        var stat=stat()
        guard fstat(fd,&stat)==0,stat.st_mode & S_IFMT == S_IFREG,stat.st_size>0,stat.st_size<=512*1024*1024 else {return nil}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:false)
        let codex=job.agent == .openAI
        let tags=["task_started","token_count","collab_agent_spawn_end","spawn_agent"].map{Data($0.utf8)}
        let target=Int(job.id.split(separator:":").last ?? "")
        var selected=false,finished=false,meter=MeterFile(),calls=0
        var children=Set<String>(),claude=ClaudeLog(),gravity=[Int:ProviderEvent]()
        func record(_ line:Data) {
            // A Window-only observer can inspect the rest of this session
            // without a second file read or changing the task's own totals.
            observe?(line)
            guard !finished else {return}
            if codex {
                guard line.count<16384,tags.contains(where:{line.range(of:$0) != nil}) else {return}
                if selected,line.range(of:tags[2]) != nil || line.range(of:tags[3]) != nil,
                   let frame=dict(line),let data=frame["payload"] as? JSON,
                   data["type"] as? String=="collab_agent_spawn_end" ||
                   (data["type"] as? String=="function_call" && data["name"] as? String=="spawn_agent") {
                    if let id=(data["call_id"] ?? data["new_agent_id"]) as? String,id.utf8.count<=256 {children.insert(id)}
                    return
                }
                let previous=meter.turns[job.id]
                meter.codex(line,only:job.id)
                selected=meter.turn==job.id
                if selected,meter.turns[job.id] != previous {
                    calls+=1
                    if let total,meter.turns[job.id]==total {finished=true}
                }
            } else if job.isClaudeCode {
                guard let row=dict(line) else {return}
                if let at=unix(row["timestamp"]),at<job.start {return}
                claude.accept(row)
                if selected && claude.start != job.start {finished=true;return}
                selected=claude.start==job.start
                if selected,let blocks=(row["message"] as? JSON)?["content"] as? [JSON] {
                    for block in blocks where block["type"] as? String=="tool_use" {
                        if let name=block["name"] as? String,["Agent","Task"].contains(name),
                           let id=block["id"] as? String,id.utf8.count<=256 {children.insert(id)}
                    }
                }
            } else if job.isGravity,let target,let row=dict(line),let step=row["step_index"] as? Int,step>=target {
                if row["type"] as? String=="USER_INPUT",step>target {finished=true;return}
                if row["type"] as? String=="SUBAGENT" {children.insert(String(step))}
                if row["type"] as? String=="PLANNER_RESPONSE",row["source"] as? String=="MODEL",
                   let model=row["model"] as? String,!model.isEmpty,
                   let at=unix(row["created_at"]),let event=CodeActivityReader.gravityEvent(row,step:step,at:at) {
                    gravity[step]=event
                }
            }
        }
        let maxLine=codex && observe==nil ? 16384:1024*1024
        var pending=Data(),overflow=false
        while (!finished || observe != nil) && !cancelled() {
            let more:Bool=autoreleasepool {
                guard let chunk=try? handle.read(upToCount:128*1024),!chunk.isEmpty else {return false}
                // Search each read in place. Only copy an incomplete line
                // across chunk boundaries, and discard oversized lines early.
                chunk.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
                    guard let base=bytes.baseAddress else {return}
                    var i=0
                    while (!finished || observe != nil) && i<bytes.count {
                        let found=memchr(base+i,10,bytes.count-i)
                        let end=found.map{base.distance(to:$0)} ?? bytes.count
                        overflow=overflow || end-i+pending.count>maxLine
                        if !overflow {
                            if found != nil && pending.isEmpty {
                                record(chunk[i..<end])
                            } else {
                                pending.append(chunk[i..<end])
                                if found != nil {record(pending)}
                            }
                        }
                        if found != nil {
                            if !pending.isEmpty {pending.removeAll(keepingCapacity:true)}
                            overflow=false
                        }
                        i=end+1
                    }
                }
                return true
            }
            if !more {break}
        }
        guard !cancelled() else {return nil}
        if codex {
            guard let amount=meter.turns[job.id],total==nil || amount==total else {return nil}
            let split=meter.splits.values.reduce(NativeSplit(),+)
            guard split.input+split.output==amount else {return nil}
            let cache=meter.cache.values.reduce(CacheSample(),+)
            let measured=cache.hit+cache.miss==split.input && split.input>0
            return TaskBreakdown(input:split.input,output:split.output,hit:measured ? cache.hit:nil,
                                 miss:measured ? cache.miss:nil,calls:calls,children:children.count)
        }
        if job.isClaudeCode {
            let rows=claude.calls.filter{$0.start==job.start}.map{call in
                ProviderEvent(id:call.id,date:call.at,total:call.amount,input:call.split?.input,output:call.split?.output,
                              hit:call.cache?.hit,miss:call.cache?.miss)
            }
            return TaskBreakdown.summary(rows,total:total,children:children.count)
        }
        return TaskBreakdown.summary(gravity.values,total:total,children:children.count)
    }
}
