import Foundation
import SQLite3
import Darwin

// Only read the short thread label, never the first prompt or reply items.
private final class ReadDB {
    let db: OpaquePointer
    init?(_ path: String) {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(path,&handle,SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX,nil) == SQLITE_OK,
              let conn=handle else {sqlite3_close(handle);return nil}
        db=conn
        sqlite3_busy_timeout(db,100)
    }
    deinit {sqlite3_close(db)}
    func statement(_ query: String) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,query,-1,&stmt,nil)==SQLITE_OK else { return nil }
        return stmt
    }
}
private func field(_ stmt: OpaquePointer,_ col:Int32) -> String {
    sqlite3_column_text(stmt,col).map {String(cString:$0)} ?? ""
}

final class CodexReader {
    private var running: [String:Job] = [:]
    private var lastSeen: [String:String] = [:]
    private var lastRead: [String:UInt64] = [:]
    private var ready = false
    private var latest: Quota?
    private(set) var watches: [String] = []
    private(set) var available=false
    private(set) var events: [ResultEvent] = []
    private(set) var historySeed=[ResultEvent]()
    var current: [Job] {Array(running.values)}
    let base = home + "/.codex/"
    private var sessions: String { base + "sessions/" }
    private func database(_ name:String,_ fallback:String) -> String {
        if fm.fileExists(atPath:base+fallback) {return base+fallback}
        let possible = (try? fm.contentsOfDirectory(atPath:base)) ?? []
        let file = possible.filter{ $0.hasPrefix(name) && $0.hasSuffix(".sqlite") && Int($0.dropFirst(name.count).dropLast(7)) != nil }.sorted{$0.localizedStandardCompare($1) == .orderedDescending}.first
        return base+(file ?? fallback)
    }
    func update() -> Quota? {
        events.removeAll(keepingCapacity:true)
        let state = database("state_","state_5.sqlite"), history = database("thread_history_","thread_history_1.sqlite")
        watches = [state,state+"-wal",history,history+"-wal"]
        guard let s = ReadDB(state),let h = ReadDB(history),
              let list=s.statement("""
              SELECT id,rollout_path,name,updated_at,originator FROM threads
              WHERE archived=0 AND (thread_source IN ('user','chatgpt_handoff') OR (thread_source IS NULL AND source IN ('vscode','cli')))
              ORDER BY updated_at DESC LIMIT 48
              """) else {available=false; return latest}
        defer {sqlite3_finalize(list)}
        guard let turn=h.statement("""
            SELECT turn_id,status,started_at,completed_at FROM thread_turns
            WHERE thread_id=?1 ORDER BY rollout_ordinal DESC LIMIT \(ready ? 1:32)
            """) else {available=false;return latest}
        defer {sqlite3_finalize(turn)}
        var next = running.filter { -$0.value.start.timeIntervalSinceNow < 12*3600 }
        var keep = Set<String>(), files=Set<String>()
        var index=0
        while sqlite3_step(list)==SQLITE_ROW {
            let key=field(list,0), file=field(list,1)
            guard UUID(uuidString:key) != nil, file.hasPrefix(sessions),
                  !file.contains("/../"), file.hasSuffix(".jsonl") else {continue}
            let modified=Date(timeIntervalSince1970:Double(sqlite3_column_int64(list,3)))
            let old = -modified.timeIntervalSinceNow > 43200
            keep.insert(key)
            if index < 3 || (!old && index < 10) {
                files.insert(file)
                if index == 0 || !old { watches.append(file) }
                if let q=readLimit(file), latest == nil || q.date > latest!.date {latest=q}
            }
            index+=1
            if ready && old && next[key] == nil {continue}
            let last = String(file.dropLast(6).suffix(36))
            let thread = UUID(uuidString:last) != nil ? last : key
            sqlite3_reset(turn)
            _ = thread.withCString{ sqlite3_bind_text(turn,1,$0,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }
            let name=String(field(list,2).split(whereSeparator:\.isNewline).joined(separator:" ").prefix(90))
            let codex = field(list,4) != "codex_work_desktop"
            var newest=true
            while sqlite3_step(turn)==SQLITE_ROW {
                defer {newest=false}
                let tid=field(turn,0), state=field(turn,1)
                let start=Date(timeIntervalSince1970:Double(sqlite3_column_int64(turn,2)))
                let stop=Date(timeIntervalSince1970:Double(sqlite3_column_int64(turn,3)))
                let job=Job(id:tid,agent:.openAI,title:name,start:start,isCodex:codex)
                let end=["completed":End.done,"failed":.fail,"interrupted":.stop][state]
                if !ready,let end,stop.timeIntervalSince1970>0 {
                    historySeed.append(ResultEvent(job:job,end:end,at:stop))
                }
                guard newest else {continue}
                if state=="inProgress" && !old {
                    next[key]=job
                } else if let end {
                    let previous=next.removeValue(forKey:key)
                    let changed=lastSeen[key] != tid+"-"+state
                    if ready && changed && (previous?.id==tid || abs(stop.timeIntervalSinceNow)<12) {
                        events.append(ResultEvent(job:job,end:end,at:stop.timeIntervalSince1970>0 ? stop:Date()))
                    }
                }
                lastSeen[key]=tid+"-"+state
            }
        }
        lastRead=lastRead.filter{files.contains($0.key)}
        lastSeen=lastSeen.filter{keep.contains($0.key)}
        running=next.filter{keep.contains($0.key)}
        if !ready {historySeed=Array(historySeed.sorted{$0.at>$1.at}.prefix(32))}
        available=true
        ready=true
        return latest
    }
    private func readLimit(_ file:String) -> Quota? {
        guard let handle = FileHandle(forReadingAtPath:file) else {return nil}
        defer {try? handle.close()}
        guard let size=try? handle.seekToEnd(),size>0,size != lastRead[file] else {return nil}
        let previous=lastRead[file] ?? 0
        lastRead[file]=size
        let changed=(size > previous && previous>0) ? (size-previous+4096):2*1024*1024
        let limit=min(size,min(changed,2*1024*1024))
        var upper=size
        let needle=Data(#""type":"token_count""#.utf8)
        while upper>size-limit {
            let lower=max(size-limit,upper>65536 ? upper-65536 : 0)
            try? handle.seek(toOffset:lower)
            guard let block=try? handle.read(upToCount:Int(upper-lower)) else {break}
            var end=block.endIndex
            while let pos=block.range(of:needle, options:.backwards,in:0..<end) {
                end=pos.lowerBound
                let begin=(block[..<end].lastIndex(of:10) ?? -1)+1
                guard end-begin < 500, let newline=block[end...].firstIndex(of:10),
                      newline-begin < 16000, let rec=dict(block.subdata(in:begin..<newline)),
                      rec["type"] as? String=="event_msg", let p=rec["payload"] as? JSON,
                      p["type"] as? String=="token_count",let raw=p["rate_limits"] as? JSON,
                      let date=unix(rec["timestamp"]),let q=Quota.parse(raw,date:date) else {continue}
                return q
            }
            if lower==size-limit {break}
            upper=lower+min(8192,(upper-lower)/2)
        }
        return nil
    }
}

enum LiveQuery {
    static let queue=DispatchQueue(label:"local.island.codex-rpc",qos:.utility)
    // Use the signed-in desktop client's own read-only RPC. No API keys or auth files.
    static func run() -> Quota? {
        guard let result=read("account/rateLimits/read") else {return nil}
        let map=result["rateLimitsByLimitId"] as? JSON
        guard let raw=(map?["codex"] ?? result["rateLimits"]) as? JSON else {return nil}
        return Quota.parse(raw,date:Date(),live:true)
    }
    static func usage() -> JSON? {read("account/usage/read")}

    private static func read(_ method:String) -> JSON? {
        let path = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        guard fm.isExecutableFile(atPath:path) else {return nil}
        let p=Process(), input=Pipe(), output=Pipe()
        p.executableURL=URL(fileURLWithPath:path)
        p.arguments=["app-server","--stdio"]
        p.currentDirectoryURL=fm.homeDirectoryForCurrentUser
        p.qualityOfService = .utility
        p.standardInput=input; p.standardOutput=output; p.standardError=FileHandle.nullDevice
        do {try p.run()} catch {return nil}
        let timeout=DispatchWorkItem { if p.isRunning {p.terminate()} }
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+10,execute:timeout)
        defer {
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
            for _ in 0..<18 where p.isRunning { usleep(30000) }
            if p.isRunning {p.terminate()}
            timeout.cancel()
        }
        func send(_ line:String) throws { try input.fileHandleForWriting.write(contentsOf:Data((line+"\n").utf8)) }
        do {
            try send(#"{"id":0,"method":"initialize","params":{"clientInfo":{"name":"agent_island","title":"Agent Island","version":"2.0.5"},"capabilities":{"experimentalApi":true}}}"#)
            var buf = Data()
            while buf.count<1048576 {
                let data=output.fileHandleForReading.availableData
                if data.isEmpty {break}
                buf.append(data)
                while let i=buf.firstIndex(of:10) {
                    let msg=dict(buf.subdata(in:buf.startIndex..<i))
                    buf.removeSubrange(buf.startIndex...i)
                    guard let obj=msg, let id=obj["id"] as? Int else {continue}
                    if obj["error"] != nil {return nil}
                    if id==0 {
                        try send(#"{"method":"initialized","params":{}}"#)
                        try send(#"{"id":1,"method":"\#(method)","params":{}}"#)
                    } else if id==1 {return obj["result"] as? JSON}
                }
            }
        } catch {return nil}
        return nil
    }
}
