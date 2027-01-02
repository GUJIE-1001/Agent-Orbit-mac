import Foundation
import CoreServices

// Observe explicit client turn and interaction events on the utility queue.
final class ProviderCompletion {
    var event:((ProviderTurn)->Void)?
    var history:(([ProviderTurn])->Void)?
    private let queue=DispatchQueue(label:"local.orbit.turns",qos:.utility)
    private var stream:FSEventStreamRef?
    private var revision=0
    private var sources=Set<ProviderID>()
    private let home:URL
    private let environment:[String:String]

    init(home:URL=fm.homeDirectoryForCurrentUser,environment:[String:String]=ProcessInfo.processInfo.environment) {
        self.home=home
        self.environment=environment.filter{
            ["KIMI_CODE_HOME","GROK_HOME","MINIMAX_DATA_DIR","DSH_HOME",
             "HERMES_HOME","OPENCLAW_HOME","OPENCODE_DATA_DIR","XDG_DATA_HOME","COPILOT_HOME","CURSOR_HOME"].contains($0.key)
        }
    }

    func watch(_ modes:[ProviderID:ProviderMode]) {
        // The selected quota source does not replace local task evidence.
        let next=Set(modes.keys.filter{$0.modes.contains(.local)})
        guard next != sources else {return}
        stop()
        guard !next.isEmpty else {return}
        let generation=revision
        let reader=ProviderTurnReader(home:home,environment:environment,enabled:next,since:Date())
        reader.emit={ [weak self] turn in
            DispatchQueue.main.async {
                guard let self, self.revision==generation, self.sources.contains(turn.provider) else {return}
                self.event?(turn)
            }
        }
        reader.history={ [weak self] turns in
            DispatchQueue.main.async {
                guard let self,self.revision==generation,self.sources.contains(.kimi) else {return}
                self.history?(turns)
            }
        }
        // The stream owns its callback context until even pending deliveries
        // have drained. A generation change also silences already queued UI work.
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(reader).toOpaque(),
            retain:{ ptr in
                _=Unmanaged<ProviderTurnReader>.fromOpaque(ptr!).retain()
                return ptr
            },release:{ ptr in
                Unmanaged<ProviderTurnReader>.fromOpaque(ptr!).release()
            },copyDescription:nil)
        let flags=FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents|kFSEventStreamCreateFlagUseCFTypes)
        guard let stream=FSEventStreamCreate(nil,{ _,context,n,paths,_,_ in
            guard let context else {return}
            let reader=Unmanaged<ProviderTurnReader>.fromOpaque(context).takeUnretainedValue()
            let changed=Unmanaged<NSArray>.fromOpaque(paths).takeUnretainedValue()
            guard n==changed.count,let list=changed as? [String] else {return}
            autoreleasepool {reader.process(list,now:Date())}
        },&context,Array(reader.paths.keys) as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.7,flags)
        else {return}
        FSEventStreamSetDispatchQueue(stream,queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return
        }
        self.stream=stream
        sources=next
        if next.contains(.kimi) {queue.async {autoreleasepool {reader.seedKimi()}}}
    }

    func stop() {
        revision+=1
        sources.removeAll()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream=nil
        }
    }
    deinit {stop()}
}

// Only inspect changed, known session files. Never enumerate a home directory
// or poll the client databases. Per-turn identifiers expire from memory.
final class ProviderTurnReader {
    private(set) var paths=[String:ProviderID]()
    var emit:((ProviderTurn)->Void)?
    var history:(([ProviderTurn])->Void)?
    private let since:Date
    private let work:KimiWork?
    private var seeded=false
    private var recent=[String:ProviderTurn]()
    init(home:URL,environment:[String:String]=[:],enabled:Set<ProviderID>,since:Date) {
        self.since=since
        work=enabled.contains(.kimi) ? KimiWork(home:home):nil
        func watch(_ id:ProviderID,_ folder:String,_ suffix:String,_ variable:String?=nil) {
            guard enabled.contains(id) else {return}
            let base:URL
            if let variable,let custom=environment[variable],custom.hasPrefix("/"),custom.count>1 {
                base=URL(fileURLWithPath:custom,isDirectory:true)
            } else {base=home.appendingPathComponent(folder,isDirectory:true)}
            paths[base.appendingPathComponent(suffix,isDirectory:true).standardizedFileURL.path]=id
        }
        watch(.grok,".grok","sessions","GROK_HOME")
        watch(.grok,".grok","agent-host/sessions","GROK_HOME")
        watch(.kimi,".kimi-code","sessions","KIMI_CODE_HOME")
        watch(.kimi,".kimi","sessions")
        if let work {paths[work.file.deletingLastPathComponent().path] = .kimi}
        watch(.qwen,".qwen","projects")
        watch(.tencent,".codebuddy","projects")
        for dir in [".workbuddy",".workbuddy-ai","Library/Application Support/WorkBuddy"] {watch(.workbuddy,dir,"projects")}
        if enabled.contains(.minimax) {
            // Watch the configured home before the client creates its database.
            if environment["MINIMAX_DATA_DIR"]?.hasPrefix("/") == true {
                watch(.minimax,".minimax","v2/sqlite","MINIMAX_DATA_DIR")
            } else if environment["MAVIS_DATA_DIR"]?.hasPrefix("/") == true {
                watch(.minimax,".mavis","v2/sqlite","MAVIS_DATA_DIR")
            } else {
                watch(.minimax,".minimax","v2/sqlite")
                watch(.minimax,".mavis","v2/sqlite")
            }
            for dir in LocalUsageIndex.miniHomes(root:home,environment:environment) {
                paths[dir.appendingPathComponent("v2/sqlite").standardizedFileURL.path] = .minimax
            }
        }
        watch(.glm,".zcode","cli/db")
        watch(.deepseek,".dsh","sessions","DSH_HOME")
        watch(.hermes,".hermes","","HERMES_HOME")
        watch(.openclaw,".openclaw","agents","OPENCLAW_HOME")
        watch(.openclaw,".openclaw","sessions","OPENCLAW_HOME")
        if enabled.contains(.opencode) {
            let ocBase:URL
            if let custom=environment["OPENCODE_DATA_DIR"],custom.hasPrefix("/"),custom.count>1 {
                ocBase=URL(fileURLWithPath:custom,isDirectory:true)
            } else if let xdg=environment["XDG_DATA_HOME"],xdg.hasPrefix("/"),xdg.count>1 {
                ocBase=URL(fileURLWithPath:xdg,isDirectory:true).appendingPathComponent("opencode",isDirectory:true)
            } else {
                ocBase=home.appendingPathComponent(".local/share/opencode",isDirectory:true)
            }
            paths[ocBase.standardizedFileURL.path] = .opencode
        }
        watch(.cursor,".cursor","projects","CURSOR_HOME")
        watch(.copilot,".copilot","session-state","COPILOT_HOME")
    }

    func seedKimi() {
        guard let work,!seeded else {return}
        process([work.file.path],now:Date())
    }

    func process(_ updates:[String],now:Date) {
        recent=recent.filter{now.timeIntervalSince($0.value.at)<90}
        var targets=[String:ProviderID]()
        for path in updates {
            guard let (folder,id)=paths.first(where:{path.hasPrefix($0.key+"/")}) else {continue}
            let parts=path.dropFirst(folder.count+1).split(separator:"/")
            guard let file=parts.last,!parts.contains("..") else {continue}
            switch id {
            case .kimi:
                if let work,folder==work.file.deletingLastPathComponent().path {
                    if path==work.file.path {targets[path]=id}
                    continue
                }
                guard file=="wire.jsonl",parts.count<=6,
                      !parts.contains("agents") || parts.dropLast().suffix(2)==["agents","main"] else {continue}
            case .grok:
                guard (file=="updates.jsonl" || file=="usage.json" || file=="summary.json" || file=="signals.json"),parts.count<=3 else {continue}
                targets[URL(fileURLWithPath:path).deletingLastPathComponent().appendingPathComponent("updates.jsonl").path]=id
                continue
            case .qwen:guard parts.count==3,parts[1]=="chats",file.hasSuffix(".jsonl") else {continue}
            case .tencent,.workbuddy:
                guard parts.count<=6,file.hasSuffix(".jsonl"),!file.hasPrefix("agent-"),
                      !parts.contains("subagents"),!parts.contains("agents") else {continue}
            case .deepseek:
                let name=file.hasSuffix(".zstd") ? file.dropLast(5):file
                guard parts.count==3,name=="session.jsonl" || (name.hasPrefix("session.v") && name.hasSuffix(".jsonl")) else {continue}
            case .minimax,.glm:
                guard parts.count==1 else {continue}
                let names=id == .glm ? ["db.sqlite"]:["session-index.sqlite","runtime-state.sqlite","usage-state.sqlite"]
                guard let db=names.first(where:{file==$0 || file==$0+"-wal" || file==$0+"-journal"}) else {continue}
                for name in id == .minimax ? Array(names.prefix(2)):[db] {targets[folder+"/"+name]=id}
                continue
            case .hermes:
                guard ["state.db","state.db-wal","state.db-journal"].contains(String(file)),parts.count<=3 else {continue}
                targets[URL(fileURLWithPath:path).deletingLastPathComponent().appendingPathComponent("state.db").path]=id
                continue
            case .opencode:
                guard ["opencode.db","opencode.db-wal","opencode.db-journal"].contains(String(file)),parts.count==1 else {continue}
                targets[folder+"/opencode.db"]=id
                continue
            case .openclaw:
                guard file.hasSuffix(".jsonl"),parts.count<=3 else {continue}
            case .cursor:
                guard file.hasSuffix(".jsonl"),parts.count==3,parts[1]=="agent-transcripts" else {continue}
            case .copilot:
                guard file=="events.jsonl",parts.count==2 else {continue}
            default:continue
            }
            targets[path]=id
        }
        // Coalesced file writes may contain both a request and its resolution.
        // Deliver only the latest state of each turn in this batch.
        var latest=[String:ProviderTurn]()
        for (path,id) in targets {
            let file=URL(fileURLWithPath:path)
            guard file.resolvingSymlinksInPath().path==path else {continue}
            let events:[ProviderTurn]
            switch id {
            case .kimi where path==work?.file.path:
                events=work?.read(now:now) ?? []
                if !seeded {
                    seeded=true
                    // The journal caps visible tasks separately. Pass through
                    // older measured turns too, without rereading the log.
                    var rows=[String:ProviderTurn]()
                    for turn in events where turn.at<=since && turn.state.ended {
                        if let prior=rows[turn.id],prior.tokens != nil || turn.tokens==nil {continue}
                        rows[turn.id]=turn
                    }
                    if !rows.isEmpty {history?(rows.values.sorted{$0.at<$1.at})}
                }
            case .minimax,.glm,.deepseek,.hermes,.opencode:events=DatabaseTurns.read(id,file:file,since:max(since,now.addingTimeInterval(-90)),now:now)
            default:events=CodeTurns.read(id,file:file,now:now)
            }
            for var event in events where event.provider==id && event.at>since && now.timeIntervalSince(event.at)<90 && event.at<=now.addingTimeInterval(2) {
                let key=ProviderTask.key(id,.log,event.id)
                if let old=latest[key] ?? recent[key] {
                    guard old.at<=event.at,!old.state.ended || old.state==event.state else {continue}
                    // Mirrored WorkBuddy roots may share the same turn while
                    // only one has a corresponding session_usage table.
                    if old.at==event.at && event.contextUsed==nil {
                        event.contextUsed=old.contextUsed
                        event.contextLimit=old.contextLimit
                    }
                    // Some clients commit the per-call output after the turn
                    // total. Deliver newly measured rows even at equal totals.
                    if old.state==event.state && old.requestID==event.requestID && old.tokens==event.tokens &&
                        old.contextUsed==event.contextUsed && old.contextLimit==event.contextLimit && old.detail==event.detail &&
                        old.start==event.start && !event.outputs.contains(where:{!old.outputs.contains($0)}) {continue}
                }
                latest[key]=event
            }
        }
        for (key,event) in latest.sorted(by:{$0.value.at<$1.value.at}) {
            if let old=recent[key],old==event {continue}
            recent[key]=event
            emit?(event)
        }
    }
}
