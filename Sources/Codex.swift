import AppKit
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

// Keep only bounded, non-secret single questions from structured tool calls.
// Other prompts still get a navigation-only reminder. In particular,
// an async tool result {"accepted":true} is not the user's answer.
struct QuestionTracker {
    private var offset:UInt64=0
    private(set) var pending=[String]()
    private var details=[String:CodexQuestion]()
    var single:CodexQuestion? {
        guard pending.count==1,let key=pending.first else {return nil}
        return details[key]
    }

    static func parse(_ arguments:Any?)->CodexQuestion? {
        let body=(arguments as? String).flatMap{dict(Data($0.utf8))} ?? arguments as? JSON
        guard let body,let rows=body["questions"] as? [JSON],rows.count==1,let row=rows.first else {return nil}
        for object in [body,row] {
            for flag in ["isSecret","is_secret","secret","sensitive","multiSelect","multiple","multi_select"] {
                if let value=object[flag],(value as? Bool) != false {return nil}
            }
        }
        func plain(_ raw:Any?,_ limit:Int)->String? {
            guard let s=raw as? String,!s.isEmpty,s.utf8.count<=limit,
                  s==s.trimmingCharacters(in:.whitespacesAndNewlines),
                  !s.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else {return nil}
            return s
        }
        guard let title=plain(row["title"] ?? row["question"],1024) else {return nil}
        var choices=[String]()
        if let options=row["options"],!(options is NSNull) {
            guard let list=options as? [Any],list.count<=8 else {return nil}
            for entry in list {
                guard let text=plain((entry as? JSON)?["label"] ?? entry,256),
                      !choices.contains(text) else {return nil}
                choices.append(text)
            }
        }
        return CodexQuestion(title:title,options:choices)
    }

    private mutating func clear(_ id:String) {
        pending.removeAll{$0==id}
        details.removeValue(forKey:id)
    }
    private static let question=Data("request_user_input".utf8)
    private static let answer=Data("send_user_message_question_reply".utf8)
    private static let output=Data("function_call_output".utf8)

    mutating func update(_ file:String,since start:Date) {
        guard let f=FileHandle(forReadingAtPath:file) else {return}
        defer {try? f.close()}
        guard let size=try? f.seekToEnd(),size != offset else {return}
        if size<offset {offset=0;pending.removeAll();details.removeAll()}
        let begin=max(offset,size>262144 ? size-262144:0)
        try? f.seek(toOffset:begin)
        guard let bytes=try? f.read(upToCount:Int(size-begin)),let end=bytes.lastIndex(of:10) else {return}
        offset=begin+UInt64(end+1)
        let complete=bytes[...end]
        if pending.isEmpty && complete.range(of:Self.question)==nil {return}
        for line in complete.split(separator:10) where line.count<65536 {
            guard line.range(of:Self.question) != nil || (!pending.isEmpty &&
                  (line.range(of:Self.answer) != nil || line.range(of:Self.output) != nil)),
                  let record=dict(line),record["type"] as? String=="response_item",
                  let at=unix(record["timestamp"]),at.timeIntervalSince(start) >= -1,
                  let item=record["payload"] as? JSON else {continue}
            consume(item)
        }
    }

    mutating func consume(_ item:JSON) {
        if let id=item["call_id"] as? String,!id.isEmpty,id.utf8.count<180 {
            if item["type"] as? String=="function_call",
               let name=item["name"] as? String,["request_user_input","request_user_input_async"].contains(name),
               !pending.contains(id),pending.count<8 {
                pending.append(id)
                if !defaults.bool(forKey:"private") {details[id]=Self.parse(item["arguments"])}
            } else if item["type"] as? String=="function_call_output",pending.contains(id) {
                let result=(item["output"] as? String).flatMap{dict(Data($0.utf8))} ?? item["output"] as? JSON
                if result?["accepted"] as? Bool != true {clear(id)}
            }
            return
        }
        let open="<send_user_message_question_reply>",close="</send_user_message_question_reply>"
        guard !pending.isEmpty,item["type"] as? String=="message",item["role"] as? String=="user",
              let content=(item["content"] as? [JSON])?.first,content["type"] as? String=="input_text",
              let body=(content["text"] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines),
              body.hasPrefix(open),body.hasSuffix(close),
              let rows=try? JSONSerialization.jsonObject(with:Data(body.dropFirst(open.count).dropLast(close.count).utf8)) as? [JSON] else {return}
        for row in rows {
            guard let key=row["questionItemId"] as? String,
                  let parts=try? JSONSerialization.jsonObject(with:Data(key.utf8)) as? [Any],
                  parts.count==3,parts[0] as? String=="request_user_input_async",let id=parts[1] as? String else {continue}
            clear(id)
        }
    }
}

final class CodexReader {
    private var questions=[String:QuestionTracker]()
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
    let base: String
    init(base: String = home + "/.codex/") {
        self.base = base.hasSuffix("/") ? base : base + "/"
    }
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
              """) else {
            available=false
            scanRecentRollouts()
            ready=true
            return latest
        }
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
                var job=Job(id:tid,agent:.openAI,title:name,start:start,isCodex:codex,threadID:UUID(uuidString:key))
                let end=["completed":End.done,"failed":.fail,"interrupted":.stop][state]
                if !ready,let end,stop.timeIntervalSince1970>0 {
                    historySeed.append(ResultEvent(job:job,end:end,at:stop))
                }
                guard newest else {continue}
                if state=="inProgress" && !old {
                    if !watches.contains(file) {watches.append(file)}
                    questions[tid,default:QuestionTracker()].update(file,since:start)
                    let pending=questions[tid]?.pending ?? []
                    job.questionID=pending.first
                    job.otherQuestionIDs=Array(pending.dropFirst())
                    job.codexQuestion=questions[tid]?.single
                    next[key]=job
                } else if let end {
                    let previous=next.removeValue(forKey:key)
                    let changed=lastSeen[key] != tid+"-"+state
                    if ready && changed && (previous?.id==tid || abs(stop.timeIntervalSinceNow)<12) {
                        if stop.timeIntervalSince1970<=0 {job.uncertain=true}
                        events.append(ResultEvent(job:job,end:end,at:stop.timeIntervalSince1970>0 ? stop:Date()))
                    }
                }
                lastSeen[key]=tid+"-"+state
            }
        }
        lastRead=lastRead.filter{files.contains($0.key)}
        lastSeen=lastSeen.filter{keep.contains($0.key)}
        running=next.filter{keep.contains($0.key)}
        let live=Set(running.values.map(\.id))
        questions=questions.filter{live.contains($0.key)}
        if !ready {historySeed=Array(historySeed.sorted{$0.at>$1.at}.prefix(32))}
        available=true
        ready=true
        return latest
    }
    // CLI / IDE-only Codex users may write rollouts without Codex Desktop SQLite.
    // Scan only the newest 3 rollout files in descending YYYY/MM/DD order.
    private func scanRecentRollouts() {
        var found=[String]()
        var watchDirs=[sessions]
        func subdirs(_ dir:String)->[String] {
            ((try? fm.contentsOfDirectory(atPath:dir)) ?? []).filter{!$0.hasPrefix(".")}.sorted(by:>)
        }
        for year in subdirs(sessions).prefix(2) {
            let yDir=sessions+year
            var isDir:ObjCBool=false
            guard fm.fileExists(atPath:yDir,isDirectory:&isDir) else {continue}
            if !isDir.boolValue {
                if year.hasPrefix("rollout-"),year.hasSuffix(".jsonl") {found.append(yDir)}
                continue
            }
            for month in subdirs(yDir).prefix(2) {
                let mDir=yDir+"/"+month
                for day in subdirs(mDir).prefix(3) {
                    let dDir=mDir+"/"+day
                    if watchDirs.count<2 {watchDirs.append(dDir)}
                    let files=((try? fm.contentsOfDirectory(atPath:dDir)) ?? [])
                        .filter{$0.hasPrefix("rollout-") && $0.hasSuffix(".jsonl")}.sorted(by:>)
                    for name in files {
                        found.append(dDir+"/"+name)
                        if found.count>=3 {break}
                    }
                    if found.count>=3 {break}
                }
                if found.count>=3 {break}
            }
            if found.count>=3 {break}
        }
        watches.append(contentsOf:watchDirs)
        var keep=Set<String>()
        for (i,file) in found.prefix(3).enumerated() {
            keep.insert(file)
            if i==0 {watches.append(file)}
            if let q=readLimit(file),latest == nil || q.date > latest!.date {latest=q}
        }
        lastRead=lastRead.filter{keep.contains($0.key)}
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
                      let date=unix(rec["timestamp"]),let q=Quota.parse(raw,date:date,allowUnscopedCodex:true) else {continue}
                return q
            }
            if lower==size-limit {break}
            upper=lower+min(8192,(upper-lower)/2)
        }
        return nil
    }
}

struct CodexRefreshPolicy {
    private(set) var lastRefresh: Date = .distantPast
    private(set) var failures = 0
    private var resetAttempts = [Int: Int]()

    static func resetBoundaries(of quota: Quota?) -> [Date] {
        [quota?.primary?.reset, quota?.week?.reset].compactMap { $0 }.sorted()
    }

    // Schedule a lightweight wake-up 30s after the earliest active reset (and one
    // fallback retry at +90s if the window still hasn't rolled over).
    func nextResetTrigger(for quota: Quota?, now: Date = Date()) -> Date? {
        guard let quota else { return nil }
        for reset in Self.resetBoundaries(of: quota) where quota.date < reset {
            let key = Int(reset.timeIntervalSince1970)
            let attempts = resetAttempts[key] ?? 0
            if attempts >= 2 { continue }
            let delay: TimeInterval = attempts == 0 ? 30 : 90
            let due = reset.addingTimeInterval(delay)
            if due > now { return due }
            if now.timeIntervalSince(reset) < 3600 { return now }
        }
        return nil
    }

    func adaptiveCooldown(active: Bool, burnPerMin: Int?, foregroundOrDesk: Bool, nearReset: Bool) -> TimeInterval {
        let base: TimeInterval
        if active || (burnPerMin ?? 0) >= 20_000 || nearReset { base = 180 }
        else if foregroundOrDesk { base = 600 }
        else { base = 1800 }
        guard failures > 0 else { return base }
        let backoff = min(1800.0, 60.0 * pow(3.0, Double(min(failures - 1, 4))))
        return max(base, backoff)
    }

    func shouldRefresh(quota: Quota?, first: Bool, active: Bool, burnPerMin: Int?,
                       foregroundOrDesk: Bool, now: Date = Date()) -> Bool {
        if let due = nextResetTrigger(for: quota, now: now), due <= now {
            let minGap: TimeInterval = failures > 0 ? min(300, 30 * pow(2, Double(min(failures, 4)))) : 25
            return now.timeIntervalSince(lastRefresh) >= minGap
        }
        let nearReset = Self.resetBoundaries(of: quota).contains {
            let left = $0.timeIntervalSince(now)
            return left > 0 && left <= 900
        }
        let cooldown = adaptiveCooldown(active: active, burnPerMin: burnPerMin,
                                        foregroundOrDesk: foregroundOrDesk, nearReset: nearReset)
        guard now.timeIntervalSince(lastRefresh) >= cooldown else { return false }
        let age = quota.map { now.timeIntervalSince($0.date) } ?? .infinity
        let expired = quota.map { ($0.primary ?? $0.week)?.fresh == false } ?? true
        if first && (age > 900 || expired) { return true }
        if expired && (foregroundOrDesk || active) { return true }
        if active && age >= cooldown { return true }
        if foregroundOrDesk && age >= cooldown { return true }
        return false
    }

    mutating func markStarted(for quota: Quota?, now: Date = Date()) {
        lastRefresh = now
        if let quota {
            for reset in Self.resetBoundaries(of: quota) where quota.date < reset && now >= reset.addingTimeInterval(25) {
                let key = Int(reset.timeIntervalSince1970)
                resetAttempts[key, default: 0] += 1
            }
        }
        if resetAttempts.count > 16 {
            let cutoff = Int(now.timeIntervalSince1970) - 86400
            resetAttempts = resetAttempts.filter { $0.key >= cutoff }
        }
    }

    mutating func markCompleted(success: Bool) {
        failures = success ? 0 : min(failures + 1, 6)
    }
}

enum LiveQuery {
    static let queue=DispatchQueue(label:"local.island.codex-rpc",qos:.utility)
    // Use the signed-in desktop or CLI client's own read-only RPC. No API keys or auth files.
    static func run() -> Quota? {
        guard let result=read("account/rateLimits/read") else {return nil}
        let map=result["rateLimitsByLimitId"] as? JSON
        guard let raw=(map?["codex"] ?? result["rateLimits"]) as? JSON else {return nil}
        return Quota.parse(raw,date:Date(),live:true,allowUnscopedCodex:true)
    }
    static func usage() -> JSON? {read("account/usage/read")}

    static func binaryPath(home:String=home,
                           appRoots:[String]=["/Applications",home+"/Applications"],
                           workspaceURLs:[URL]?=nil) -> String? {
        var candidates=[String]()
        let bundles=workspaceURLs ?? [
            NSWorkspace.shared.urlForApplication(withBundleIdentifier:Agent.openAI.bundle),
            NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.openai.chat")
        ].compactMap{$0}
        for app in bundles {
            candidates.append(app.appendingPathComponent("Contents/Resources/codex").path)
            candidates.append(app.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex").path)
        }
        for root in appRoots {
            candidates.append(root+"/Codex.app/Contents/Resources/codex")
            candidates.append(root+"/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
        }
        let dirs=["/opt/homebrew/bin","/usr/local/bin","/opt/local/bin",
                  home+"/.local/bin",home+"/.bun/bin",home+"/.npm-global/bin",home+"/.npm/bin",
                  home+"/.volta/bin",home+"/.local/share/pnpm",home+"/.local/share/mise/shims",home+"/.asdf/shims"]
        for dir in dirs {candidates.append(dir+"/codex")}
        for (sub,tail) in [(".nvm/versions/node","bin/codex"),
                           (".local/share/fnm/node-versions","installation/bin/codex"),
                           ("Library/Application Support/fnm/node-versions","installation/bin/codex")] {
            let folder=home+"/"+sub
            if let versions=(try? fm.contentsOfDirectory(atPath:folder))?
                .filter({$0.hasPrefix("v")})
                .sorted(by:{$0.localizedStandardCompare($1) == .orderedDescending}) {
                for v in versions.prefix(16) {candidates.append(folder+"/"+v+"/"+tail)}
            }
        }
        var seen=Set<String>()
        for path in candidates where seen.insert(path).inserted {
            if fm.isExecutableFile(atPath:path) {return path}
        }
        return nil
    }

    private static func read(_ method:String) -> JSON? {
        guard let path=binaryPath() else {return nil}
        let p=Process(), input=Pipe(), output=Pipe()
        p.executableURL=URL(fileURLWithPath:path)
        p.arguments=["app-server","--stdio"]
        p.currentDirectoryURL=fm.homeDirectoryForCurrentUser
        let parent=URL(fileURLWithPath:path).deletingLastPathComponent().path
        let envPath=[parent,"/opt/homebrew/bin","/usr/local/bin",home+"/.local/bin",home+"/.bun/bin",
                     home+"/.volta/bin","/usr/bin","/bin","/usr/sbin","/sbin"].joined(separator:":")
        p.environment=["HOME":home,"PATH":envPath,"LANG":"en_US.UTF-8","NO_COLOR":"1",
                       "NO_UPDATE_NOTIFIER":"1","DO_NOT_TRACK":"1"]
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
            try send(#"{"id":0,"method":"initialize","params":{"clientInfo":{"name":"agent_island","title":"Agent Orbit","version":"2.0.8"},"capabilities":{"experimentalApi":true}}}"#)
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
