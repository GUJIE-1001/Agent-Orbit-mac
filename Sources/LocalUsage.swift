import Foundation
import CryptoKit
import Darwin

// The in-memory index retains file metadata and usage, never conversation
// text. The owner calls this on its background refresh queue.
enum LocalUsage {
    private static let archiveURL:URL? = {
        #if VERIFY
        return nil
        #else
        return fm.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?
            .appendingPathComponent("Agent Island/provider-archive-v1.plist")
        #endif
    }()
    private static let index = LocalUsageIndex(root: fm.homeDirectoryForCurrentUser,
                                               environment: ProcessInfo.processInfo.environment,
                                               archive: archiveURL)
    static func read(_ provider: ProviderID) -> [ProviderEvent] { index.read(provider) }
    static func deepSeekHistory() -> [ProviderTurn] { index.deepSeekHistory() }
}

final class LocalUsageIndex {
    private let root: URL
    private let environment: [String:String]
    private let archiveURL: URL?
    private let lock = NSLock()
    private var cache = [ProviderID:[URL:Entry]]()
    private var archivedEvents = [String:[String:ProviderEvent]]()
    private var archiveLoaded = false
    private var deepSeekTurns=[ProviderTurn]()

    func deepSeekHistory()->[ProviderTurn] {
        lock.lock(); defer {lock.unlock()}
        return deepSeekTurns
    }

    init(root:URL, environment:[String:String] = [:], archive:URL? = nil) {
        self.root=root
        self.archiveURL=archive
        self.environment=environment.filter {
            ["GROK_HOME","KIMI_CODE_HOME","DSH_HOME","MINIMAX_DATA_DIR","MAVIS_DATA_DIR","HERMES_HOME","OPENCLAW_HOME","OPENCODE_DATA_DIR","XDG_DATA_HOME","COPILOT_HOME","CURSOR_HOME"].contains($0.key)
        }
    }
    private func loadArchiveIfNeeded() {
        guard !archiveLoaded else {return}
        archiveLoaded=true
        guard let archiveURL,let data=try? Data(contentsOf:archiveURL,options:.mappedIfSafe),
              let saved=try? PropertyListDecoder().decode([String:[String:ProviderEvent]].self,from:data) else {return}
        archivedEvents=saved
    }
    private func saveArchive() {
        guard let archiveURL else {return}
        let encoder=PropertyListEncoder()
        encoder.outputFormat = .binary
        try? fm.createDirectory(at:archiveURL.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try? encoder.encode(archivedEvents).write(to:archiveURL,options:.atomic)
    }
    // Both names are still used by MiniMax Code. Never follow a profile
    // alias into an unrelated directory or count a linked store twice.
    static func miniHomes(root:URL,environment:[String:String])->[URL] {
        func directory(_ url:URL)->Bool {
            var st=stat()
            return lstat(url.path,&st)==0 && st.st_mode & S_IFMT == S_IFDIR &&
                url.resolvingSymlinksInPath().path==url.standardizedFileURL.path
        }
        for key in ["MINIMAX_DATA_DIR","MAVIS_DATA_DIR"] {
            if let raw=environment[key],raw.hasPrefix("/"),raw.count>1 {
                let dir=URL(fileURLWithPath:raw,isDirectory:true)
                return directory(dir) ? [dir]:[]
            }
        }
        let names=[".minimax",".mavis"]
        return ((try? fm.contentsOfDirectory(atPath:root.path)) ?? []).filter { file in
            names.contains { file==$0 || (file.hasPrefix($0+"-") && file.count>$0.count+1) }
        }.sorted().map{root.appendingPathComponent($0,isDirectory:true)}.filter(directory)
    }
    private func base(_ path:String, _ variable:String? = nil) -> URL {
        if let variable, let override=environment[variable], override.hasPrefix("/"), override.count>1 {
            return URL(fileURLWithPath:override, isDirectory:true)
        }
        return root.appendingPathComponent(path,isDirectory:true)
    }

    private struct Stamp:Equatable {
        let inode:UInt64, size:Int64, seconds:Int, nanoseconds:Int
        init?(_ file:URL) {
            var st=stat()
            guard lstat(file.path,&st)==0, st.st_mode & S_IFMT == S_IFREG else {return nil}
            inode=st.st_ino; size=st.st_size
            seconds=st.st_mtimespec.tv_sec; nanoseconds=st.st_mtimespec.tv_nsec
        }
    }
    private struct Entry {
        let stamp:Stamp
        var companion:Stamp? // WAL or Grok session metadata
        var events=[ProviderEvent]()
        var ended=[ProviderTurn]()
        var total:Int { events.reduce(0){$0+$1.total} }
        var finalEvent:ProviderEvent? // valid last JSON value without LF
        var offset:UInt64=0
        var boundary=Data()
    }

    // Only descend into known client session directories. Skip symlinks,
    // artifacts and unrelated project content, especially copied worktrees.
    private func findFiles(_ folder:URL, depth:Int, snapshots:Bool, cancelled:()->Bool, _ accepts:(URL)->Bool) -> [URL] {
        let keys:Set<URLResourceKey>=[.isSymbolicLinkKey,.isRegularFileKey,.isDirectoryKey]
        guard (try? folder.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false,
              folder.resolvingSymlinksInPath().path==folder.standardizedFileURL.path,
              let iterator=fm.enumerator(at:folder,includingPropertiesForKeys:Array(keys),
                                         options:[.skipsHiddenFiles,.skipsPackageDescendants]) else {return []}
        var found=[URL]()
        for case let file as URL in iterator {
            if cancelled() {return []}
            guard let values=try? file.resourceValues(forKeys:keys), values.isSymbolicLink != true
            else {iterator.skipDescendants(); continue}
            if values.isDirectory==true {
                if iterator.level>=depth || (!snapshots && file.lastPathComponent=="snapshots") ||
                    ["worktrees","artifacts","attachments","files","images","node_modules"].contains(file.lastPathComponent) {
                    iterator.skipDescendants()
                }
            } else if values.isRegularFile==true && accepts(file) {found.append(file)}
        }
        return found
    }

    func read(_ provider:ProviderID) -> [ProviderEvent] {
        lock.lock(); defer {lock.unlock()}
        return read(provider,capture:nil,cancelled:{false})
    }

    // On-demand readers never touch the shared cursor, retained history or
    // archive writer. Drop each scratch index as soon as its provider is done.
    func facts(_ providers:Set<ProviderID>,cancelled:()->Bool)->[UsageFact] {
        var result=[UsageFact]()
        for id in ProviderID.allCases where providers.contains(id) {
            guard !cancelled() else {return []}
            let capture=LocalFactCapture()
            let scratch=LocalUsageIndex(root:root,environment:environment)
            let rows=scratch.read(id,capture:capture,cancelled:cancelled)
            for row in rows {
                guard !cancelled() else {return []}
                result.append(capture.fact(row,provider:id))
            }
        }
        return cancelled() ? []:result
    }

    private func read(_ provider:ProviderID,capture:LocalFactCapture?,cancelled:()->Bool) -> [ProviderEvent] {
        func files(_ folder:URL,depth:Int,snapshots:Bool=false,_ accepts:(URL)->Bool)->[URL] {
            guard !cancelled() else {return []}
            return findFiles(folder,depth:depth,snapshots:snapshots,cancelled:cancelled,accepts)
        }
        loadArchiveIfNeeded()
        let previous=cache[provider] ?? [:]
        var current=[URL:Entry]()
        var desktop=Set<URL>()
        var exclude=Set<URL>()
        func present(_ url:URL)->Bool {
            guard let item=current[url] else {return false}
            return !item.events.isEmpty || item.finalEvent != nil
        }
        func scanDB(_ db:URL) {
            guard db.resolvingSymlinksInPath().path==db.standardizedFileURL.path else {return}
            scan(db,companion:URL(fileURLWithPath:db.path+"-wal"))
        }
        func opencodeBase()->URL {
            if let override=environment["OPENCODE_DATA_DIR"],override.hasPrefix("/"),override.count>1 {
                return URL(fileURLWithPath:override,isDirectory:true)
            }
            if let xdg=environment["XDG_DATA_HOME"],xdg.hasPrefix("/"),xdg.count>1 {
                return URL(fileURLWithPath:xdg,isDirectory:true).appendingPathComponent("opencode",isDirectory:true)
            }
            return root.appendingPathComponent(".local/share/opencode",isDirectory:true)
        }
        func scan(_ file:URL, companion:URL?=nil, lines:Bool=false) {
            guard !cancelled(),let stamp=Stamp(file) else {return}
            let extra=companion.flatMap(Stamp.init)
            let old=previous[file]
            if let old, stamp==old.stamp, extra==old.companion {
                current[file]=old
                return
            }
            var entry=Entry(stamp:stamp,companion:extra)
            if provider == .deepseek && file.pathExtension != "json" {
                let snapshot=autoreleasepool { DatabaseTurns.harnessHistory(file) }
                entry.events=snapshot.usage
                entry.ended=Array(snapshot.turns.filter{ $0.state.ended }.suffix(32))
                current[file]=entry
                return
            }
            switch file.pathExtension {
            case "sqlite","db":
                guard let rows=LocalUsageSQLite.read(file,provider:provider,capture:capture,cancelled:cancelled) else {
                    current[file]=old // transient lock; retry next time
                    return
                }
                entry.events=rows
            default:
                if provider == .grok, let companion, let meta=Self.json(companion),
                   (meta["session_kind"] as? String)?.hasPrefix("subagent")==true {
                    // The parent's usage ledger already includes helpers.
                    current[file]=entry
                    return
                }
                if lines {
                    guard Self.readLines(file,provider:provider,old:old,into:&entry,capture:capture,cancelled:cancelled) else {
                        current[file]=old
                        return
                    }
                } else {
                    autoreleasepool {
                        guard let json=Self.json(file) else {return}
                        if provider == .grok {
                            entry.events=Self.grokUsage(json,capture:capture)
                        } else if provider == .opencode {
                            if let event=Self.opencodeMessage(json,id:file.deletingPathExtension().lastPathComponent) {
                                entry.events=[event]
                                capture?.record(event,row:json)
                            }
                        } else if let event=Self.harness(json,id:file.deletingPathExtension().lastPathComponent) {
                            entry.events=[event]
                        }
                    }
                }
            }
            current[file]=entry
        }
        switch provider {
        case .grok:
            let dir=base(".grok","GROK_HOME")
            let found=["agent-host/sessions","sessions"].flatMap { path in
                files(dir.appendingPathComponent(path),depth:3) {
                    ["usage.json","updates.jsonl"].contains($0.lastPathComponent)
                }
            }
            var summarized=Set<String>()
            for suffix in ["json","jsonl"] {
                for file in found where file.pathExtension==suffix {
                    let session=file.deletingLastPathComponent()
                    if summarized.contains(session.lastPathComponent) {continue}
                    scan(file,companion:session.appendingPathComponent("summary.json"),lines:suffix=="jsonl")
                    if present(file) {summarized.insert(session.lastPathComponent)}
                }
            }
            // Inference logs and turn summaries can cover the same calls
            // without a common ID, so never add one entire log to the other.
            let log=dir.appendingPathComponent("logs/unified.jsonl")
            if summarized.isEmpty,log.resolvingSymlinksInPath().path==log.standardizedFileURL.path {
                scan(log,lines:true)
            }
        case .kimi:
            let work=base("Library/Application Support/kimi-desktop/daimon-share/daimon/runtime/kimi-code/home")
            for dir in [base(".kimi-code","KIMI_CODE_HOME"),base(".kimi"),work] {
                for file in files(dir.appendingPathComponent("sessions"),depth:6,{$0.lastPathComponent=="wire.jsonl"}) {
                    scan(file,lines:true)
                    if dir==work {desktop.insert(file)}
                }
            }
        case .qwen:
            for file in files(base(".qwen/projects"),depth:4,{
                $0.pathExtension=="jsonl" && $0.deletingLastPathComponent().lastPathComponent=="chats"
            }) {scan(file,lines:true)}
        case .deepseek:
            let dir=base(".dsh","DSH_HOME")
            for file in files(dir.appendingPathComponent("storages/session_projcache/sessions"),depth:1,{$0.pathExtension=="json"}) {
                scan(file)
            }
            let logs=dir.appendingPathComponent("sessions"), depth=logs.pathComponents.count+3
            for file in files(logs,depth:3,{
                $0.pathComponents.count==depth &&
                $0.lastPathComponent.hasPrefix("session.") && ["jsonl","zstd"].contains($0.pathExtension)
            }) {scan(file)}
        case .tencent:
            for file in files(base(".codebuddy/projects"),depth:6,{$0.pathExtension=="jsonl"}) {
                scan(file,lines:true)
            }
            if !current.keys.contains(where:present) {
                let logs=base("Library/Application Support/CodeBuddyExtension/Logs")
                for file in files(logs,depth:5,{$0.pathExtension=="log"}) {scan(file,lines:true)}
            }
        case .workbuddy:
            let homes=[base(".workbuddy"),base(".workbuddy-ai"),base("Library/Application Support/WorkBuddy")]
            var detailed=false
            for dir in homes {
                for file in files(dir.appendingPathComponent("projects"),depth:6,{$0.pathExtension=="jsonl"}) {
                    scan(file,lines:true)
                    if present(file) {detailed=true}
                }
            }
            if !detailed {
                for dir in homes {scanDB(dir.appendingPathComponent("workbuddy.db"))}
            }
        case .glm:
            let db=base(".zcode/cli/db/db.sqlite")
            scanDB(db)
            if !present(db) {
                for file in files(base(".zcode/projects"),depth:7,{$0.pathExtension=="jsonl"}) {scan(file,lines:true)}
            }
        case .minimax:
            for home in Self.miniHomes(root:root,environment:environment) {
                let dir=home.appendingPathComponent("v2")
                var store:URL?
                for name in ["usage-state","runtime-state"] {
                    let db=dir.appendingPathComponent("sqlite/\(name).sqlite")
                    scanDB(db)
                    if present(db) {store=db;break}
                }
                let logs=files(dir.appendingPathComponent("sessions"),depth:7,snapshots:true) {
                    $0.lastPathComponent=="messages.jsonl" || ($0.pathExtension=="jsonl" &&
                        $0.deletingLastPathComponent().lastPathComponent=="snapshots" &&
                        $0.lastPathComponent.hasPrefix("g") && $0.lastPathComponent.contains("--"))
                }
                for file in logs {scan(file,lines:true)}
                // A compacted transcript, its snapshots and the runtime
                // projection overlap. Compare after collapsing copied IDs.
                if let store {
                    var seen=[String:Int]()
                    for file in logs {
                        guard let item=current[file] else {continue}
                        for row in item.events {seen[row.id]=max(seen[row.id] ?? 0,row.total)}
                        if let row=item.finalEvent {seen[row.id]=max(seen[row.id] ?? 0,row.total)}
                    }
                    if seen.values.reduce(0,+)>(current[store]?.total ?? 0) {exclude.insert(store)}
                    else {exclude.formUnion(logs)}
                }
            }
        case .hermes:
            let dir=base(".hermes","HERMES_HOME")
            scanDB(dir.appendingPathComponent("state.db"))
            for db in files(dir.appendingPathComponent("profiles"),depth:2,{$0.lastPathComponent=="state.db"}) {
                scanDB(db)
            }
        case .openclaw:
            let dir=base(".openclaw","OPENCLAW_HOME")
            for file in files(dir.appendingPathComponent("agents"),depth:3,{
                $0.pathExtension=="jsonl" && $0.deletingLastPathComponent().lastPathComponent=="sessions"
            }) {scan(file,lines:true)}
            for file in files(dir.appendingPathComponent("sessions"),depth:1,{$0.pathExtension=="jsonl"}) {
                scan(file,lines:true)
            }
        case .opencode:
            let dir=opencodeBase()
            let db=dir.appendingPathComponent("opencode.db")
            scanDB(db)
            if !present(db) {
                for file in files(dir.appendingPathComponent("storage/message"),depth:2,{$0.pathExtension=="json"}) {
                    scan(file)
                }
            }
        case .cursor:
            let dir=base(".cursor","CURSOR_HOME")
            for file in files(dir.appendingPathComponent("projects"),depth:3,{
                $0.pathExtension=="jsonl" && $0.deletingLastPathComponent().lastPathComponent=="agent-transcripts"
            }) {scan(file,lines:true)}
            for db in files(dir.appendingPathComponent("chats"),depth:3,{$0.lastPathComponent=="store.db"}) {
                scanDB(db)
            }
        case .copilot:
            let dir=base(".copilot","COPILOT_HOME")
            for file in files(dir.appendingPathComponent("session-state"),depth:2,{$0.lastPathComponent=="events.jsonl"}) {
                scan(file,lines:true)
            }
        default: break
        }
        guard !cancelled() else {return []}
        cache[provider]=current
        var archiveDirty=false
        if archiveURL != nil {
            var retained=archivedEvents[provider.rawValue] ?? [:]
            for (file,old) in previous where current[file]==nil {
                for row in old.events where row.usable {
                    if let prior=retained[row.id],prior.total>=row.total {continue}
                    retained[row.id]=row
                    archiveDirty=true
                }
                if let row=old.finalEvent,row.usable {
                    if let prior=retained[row.id],prior.total>=row.total {continue}
                    retained[row.id]=row
                    archiveDirty=true
                }
            }
            if archiveDirty {
                if retained.count>50_000 {
                    retained=Dictionary(uniqueKeysWithValues:retained.values.sorted{$0.date>$1.date}.prefix(50_000).map{($0.id,$0)})
                }
                archivedEvents[provider.rawValue]=retained
                saveArchive()
            }
        }
        if provider == .deepseek {
            // The archive, live log and projection describe the same session.
            // Prefer a complete timeline. A truncated log must never replace a
            // larger checkpoint, nor should its remaining tail be counted twice.
            var logs=[String:Entry](), snapshots=[String:ProviderEvent]()
            for (file,entry) in current {
                if file.pathExtension=="json" {
                    snapshots[file.deletingPathExtension().lastPathComponent]=entry.events.first
                    continue
                }
                let id=file.deletingLastPathComponent().lastPathComponent
                if let old=logs[id], old.total>entry.total || (old.total==entry.total && old.ended.count>=entry.ended.count) {continue}
                logs[id]=entry
            }
            deepSeekTurns=Array(logs.values.flatMap(\.ended).sorted{$0.at>$1.at}.prefix(32))
            var events=[ProviderEvent]()
            var liveIDs=Set<String>()
            for (id,log) in logs where log.total >= (snapshots[id]?.total ?? 0) {
                snapshots[id]=nil
                events+=log.events
                for e in log.events {liveIDs.insert(e.id)}
            }
            for e in snapshots.values {
                events.append(e)
                liveIDs.insert(e.id)
            }
            if let retained=archivedEvents[provider.rawValue] {
                for row in retained.values where liveIDs.insert(row.id).inserted {events.append(row)}
            }
            return events.sorted{$0.date==$1.date ? $0.id<$1.id : $0.date<$1.date}
        }
        // Client imports and forks can replay a message in a different file.
        var unique=[String:ProviderEvent]()
        func merge(_ event:ProviderEvent) {
            if let first=unique[event.id] {
                if first.total>event.total {return}
                if first.total==event.total {
                    if first.hit != nil && event.hit==nil {return}
                    if (first.hit==nil)==(event.hit==nil),first.date<=event.date {return}
                }
            }
            unique[event.id]=event
        }
        for (file,entry) in current where !exclude.contains(file) {
            let work=desktop.contains(file)
            func accept(_ item:ProviderEvent) {
                var event=item
                if work {event.model="kimi-work"}
                merge(event)
            }
            entry.events.forEach(accept)
            if let event=entry.finalEvent {accept(event)}
        }
        if let retained=archivedEvents[provider.rawValue] {
            for row in retained.values {merge(row)}
        }
        return unique.values.sorted { $0.date == $1.date ? $0.id<$1.id : $0.date<$1.date }
    }

    private static func json(_ file:URL) -> JSON? {
        guard let stamp=Stamp(file), stamp.size<=16*1024*1024,
              let data=try? Data(contentsOf:file) else {return nil}
        return dict(data)
    }

    // Append-only streams: verify the previous end before resuming. Never
    // retain a plaintext fragment of a prompt or a partial final line.
    private static func readLines(_ file:URL,provider:ProviderID,old:Entry?,into entry:inout Entry,
                                  capture:LocalFactCapture?,cancelled:()->Bool) -> Bool {
        let fd=open(file.path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {return false}
        let stream=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? stream.close()}
        var metadata=stat()
        guard fstat(fd,&metadata)==0,metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_ino==entry.stamp.inode else {return false}
        func boundary(_ position:UInt64) throws -> Data {
            let count=min(2048,Int(position))
            try stream.seek(toOffset:position-UInt64(count))
            return Data(SHA256.hash(data:try stream.read(upToCount:count) ?? Data()))
        }
        do {
            if let old, old.stamp.inode==entry.stamp.inode, entry.stamp.size>old.stamp.size,
               old.offset>0, try boundary(old.offset)==old.boundary {
                entry.offset=old.offset
                entry.events=old.events
            }
            try stream.seek(toOffset:entry.offset)
            let unified=provider == .grok && file.lastPathComponent=="unified.jsonl"
            let ide=provider == .tencent && file.pathExtension=="log"
            let needle=Data((provider == .qwen ? "usageMetadata" : provider == .grok ?
                (unified ? "shell.turn.inference_done":"turn_completed") : provider == .copilot ? "Tokens" : "usage").utf8)
            let extra:Data?=(provider == .tencent || provider == .workbuddy) ? Data("rawUsage".utf8)
                : provider == .minimax ? Data("advisor".utf8)
                : provider == .cursor ? Data("tokenUsage".utf8)
                : provider == .copilot ? Data("usage".utf8) : nil
            let buddy=provider == .workbuddy ? "workbuddy":(file.pathComponents.contains(".codebuddy") ? "codebuddy":"workbuddy")
            let sessionDir=file.deletingLastPathComponent().lastPathComponent
            var cursorSession=LocalFactCapture.CursorSession()
            var workspace=ProjectLocation()
            let header=capture != nil && (provider == .copilot || provider == .openclaw)
                ? Data((provider == .copilot ? #""session.start""#:#""session""#).utf8):nil
            func parse(_ line:Data)->[ProviderEvent] {
                let metered=line.range(of:needle) != nil || extra.map({line.range(of:$0) != nil})==true
                if provider == .cursor,let capture {
                    guard let json=dict(line) else {return []}
                    let event=metered ? Self.line(json,provider:provider):nil
                    cursorSession.observe(json,event:event,capture:capture)
                    return event.map{[$0]} ?? []
                }
                if let header,line.range(of:header) != nil,let row=dict(line),
                   row["type"] as? String == (provider == .copilot ? "session.start":"session") {
                    workspace=ProjectLocation()
                    if let data=row["data"] as? JSON {
                        if let context=data["context"] as? JSON {workspace.update(context)}
                        workspace.update(data)
                    }
                    workspace.update(row)
                }
                guard metered else {return []}
                if ide {return Self.buddyReport(line).map{[$0]} ?? []}
                guard let json=dict(line) else {return []}
                if provider == .copilot {
                    let rows=Self.copilotLine(json,session:sessionDir)
                    if let capture,json["type"] as? String != "session.shutdown" {
                        for event in rows {capture.record(event,row:json["data"] as? JSON ?? json,workspace:workspace)}
                    }
                    return rows
                }
                let sample:ProviderEvent?
                if provider == .tencent || provider == .workbuddy {sample=Self.buddy(json,client:buddy)}
                else if unified {sample=Self.grokInference(json)}
                else {sample=Self.line(json,provider:provider)}
                guard let event=sample else {return []}
                capture?.record(event,row:unified ? json["ctx"] as? JSON ?? json:json,workspace:workspace)
                return [event]
            }
            var pending=Data(), skip=false, position=entry.offset
            while let chunk=try autoreleasepool(invoking:{try stream.read(upToCount:256*1024)}), !chunk.isEmpty {
                guard !cancelled() else {return false}
                var cursor=chunk.startIndex
                while cursor<chunk.endIndex {
                    let end=chunk[cursor...].firstIndex(of:10) ?? chunk.endIndex
                    if pending.count+end-cursor>4*1024*1024 {skip=true; pending.removeAll()}
                    if !skip {pending.append(chunk[cursor..<end])}
                    if end==chunk.endIndex {break}
                    if !skip {
                        let parsed=autoreleasepool(invoking:{parse(pending)})
                        if !parsed.isEmpty {entry.events.append(contentsOf:parsed)}
                    }
                    skip=false
                    pending.removeAll(keepingCapacity:true)
                    cursor=end+1
                    entry.offset=position+UInt64(cursor-chunk.startIndex)
                }
                position+=UInt64(chunk.count)
            }
            if !skip,!pending.isEmpty {
                // A later append will reparse this line from the prior LF.
                let tail=parse(pending)
                if tail.count==1 {entry.finalEvent=tail[0]}
                else if tail.count>1 {entry.events.append(contentsOf:tail)}
            }
            if provider == .copilot {
                let detailed=entry.events.contains{!$0.id.hasPrefix("local:copilot-summary:")} ||
                    (entry.finalEvent.map{!$0.id.hasPrefix("local:copilot-summary:")} ?? false)
                if detailed {
                    entry.events.removeAll{$0.id.hasPrefix("local:copilot-summary:")}
                    if entry.finalEvent?.id.hasPrefix("local:copilot-summary:") == true {entry.finalEvent=nil}
                }
            }
            if entry.offset>0 {entry.boundary=try boundary(entry.offset)}
            return true
        } catch {return false}
    }
}
