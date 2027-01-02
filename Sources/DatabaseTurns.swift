import Foundation
import SQLite3
import Darwin
import CryptoKit

// Snapshots, never deltas. A model request, tool result or usage update
// cannot finish an entire task. The watcher owns cross-notification dedup.
enum DatabaseTurns {
    static func read(_ provider:ProviderID,file:URL,since:Date,now:Date) -> [ProviderTurn] {
        let turns:[ProviderTurn]
        switch provider {
        case .minimax:
            guard ["session-index.sqlite","runtime-state.sqlite"].contains(file.lastPathComponent),
                  let db=Store(file) else {return []}
            turns=mini(db,file:file,since:since,now:now)
        case .glm:
            guard file.lastPathComponent=="db.sqlite",let db=Store(file) else {return []}
            turns=zcode(db,since:since,now:now)
        case .deepseek:
            turns=harnessHistory(file,now:now).turns
        case .hermes:
            guard file.lastPathComponent=="state.db",let db=Store(file) else {return []}
            turns=hermes(db,since:since,now:now)
        case .opencode:
            guard file.lastPathComponent=="opencode.db",let db=Store(file) else {return []}
            turns=opencode(db,since:since,now:now)
        default:return []
        }
        var unique=[String:ProviderTurn]()
        for turn in turns where turn.at>since && turn.at.timeIntervalSince(now)<=2 {
            if let old=unique[turn.id],old.at>turn.at || old.state.ended {continue}
            unique[turn.id]=turn
        }
        return unique.values.sorted{$0.at==$1.at ? $0.id<$1.id : $0.at<$1.at}
    }

    private static func hermes(_ db:Store,since:Date,now:Date)->[ProviderTurn] {
        guard db.has("sessions","started_at") else {return []}
        let hasCtx=db.has("sessions","context_tokens") && db.has("sessions","context_limit")
        var out=[ProviderTurn]()
        var raw:OpaquePointer?
        let ctxCols=hasCtx ? ", context_tokens, context_limit":", NULL, NULL"
        let sql="""
            SELECT id, started_at, ended_at, end_reason,
                   COALESCE(input_tokens,0), COALESCE(output_tokens,0),
                   COALESCE(cache_read_tokens,0), COALESCE(cache_write_tokens,0)\(ctxCols)
              FROM sessions
             WHERE COALESCE(ended_at, started_at) >= ?1
             ORDER BY COALESCE(ended_at, started_at) DESC LIMIT 16
            """
        guard sqlite3_prepare_v2(db.db,sql,-1,&raw,nil)==SQLITE_OK,let stmt=raw else {return []}
        defer {sqlite3_finalize(stmt)}
        sqlite3_bind_double(stmt,1,since.timeIntervalSince1970)
        while sqlite3_step(stmt)==SQLITE_ROW {
            let row=Row(stmt:stmt)
            guard let id=row.text(0) else {continue}
            let started=sqlite3_column_double(stmt,1)
            let hasEnd=sqlite3_column_type(stmt,2) != SQLITE_NULL
            let ended=hasEnd ? sqlite3_column_double(stmt,2):0
            let start=Date(timeIntervalSince1970:started)
            let at=hasEnd && ended>0 ? Date(timeIntervalSince1970:ended):start
            guard at<=now.addingTimeInterval(2) else {continue}
            let reason=row.text(3)?.lowercased() ?? ""
            let state:ProviderTurn.State = !hasEnd ? .running
                : (reason.contains("error") || reason.contains("fail")) ? .failed
                : (reason.contains("cancel") || reason.contains("interrupt")) ? .cancelled : .done
            let input=Int(sqlite3_column_int64(stmt,4))
            let output=Int(sqlite3_column_int64(stmt,5))
            let read=Int(sqlite3_column_int64(stmt,6))
            let write=Int(sqlite3_column_int64(stmt,7))
            let total=input+output+read+write
            let ctx=hasCtx ? TurnContext(row.number(8),row.number(9)):nil
            let span=hasEnd && ended>started ? ended-started:nil
            var outputs=[ProviderTurn.Output]()
            if output>0,now.timeIntervalSince(at)<10 {
                outputs.append(.init(id:"hermes:\(id)",at:at,count:output,duration:span.flatMap{$0>=0.2 && $0<=300 ? $0:nil}))
            }
            let breakdown:TaskBreakdown?=total>0 ? TaskBreakdown(input:input+read+write,output:output,hit:read,miss:input+write,calls:nil,children:nil):nil
            out.append(ProviderTurn(provider:.hermes,id:"hermes:"+id,start:start,at:at,state:state,
                                    tokens:total>0 ? total:nil,outputs:outputs,
                                    contextUsed:ctx?.used,contextLimit:ctx?.limit,detail:breakdown))
        }
        return out
    }

    private static func opencode(_ db:Store,since:Date,now:Date)->[ProviderTurn] {
        guard db.has("message","data") else {return []}
        var out=[ProviderTurn]()
        var raw:OpaquePointer?
        let sql="""
            SELECT id, session_id, time_created, time_updated,
                   json_extract(data,'$.time.created'),
                   json_extract(data,'$.time.completed'),
                   json_extract(data,'$.finish'),
                   json_extract(data,'$.tokens.input'),
                   json_extract(data,'$.tokens.output'),
                   json_extract(data,'$.tokens.cache.read'),
                   json_extract(data,'$.tokens.cache.write'),
                   json_extract(data,'$.tokens.total'),
                   json_extract(data,'$.modelID'),
                   json_extract(data,'$.contextWindow')
              FROM message
             WHERE json_valid(data) AND json_extract(data,'$.role')='assistant'
               AND COALESCE(time_updated, time_created) >= ?1
             ORDER BY COALESCE(time_updated, time_created) DESC LIMIT 24
            """
        guard sqlite3_prepare_v2(db.db,sql,-1,&raw,nil)==SQLITE_OK,let stmt=raw else {return []}
        defer {sqlite3_finalize(stmt)}
        sqlite3_bind_int64(stmt,1,Int64(since.timeIntervalSince1970*1000))
        while sqlite3_step(stmt)==SQLITE_ROW {
            let row=Row(stmt:stmt)
            guard let id=row.text(0) else {continue}
            func msDate(_ col:Int32)->Date? {
                guard sqlite3_column_type(stmt,col) != SQLITE_NULL else {return nil}
                return unix(sqlite3_column_double(stmt,col))
            }
            let start=msDate(4) ?? msDate(2)
            let completed=msDate(5)
            let at=completed ?? msDate(3) ?? start
            guard let at,at<=now.addingTimeInterval(2) else {continue}
            let finish=row.text(6)?.lowercased()
            let state:ProviderTurn.State = completed==nil && finish==nil ? .running
                : (finish=="error" || finish=="length") ? .failed
                : (finish=="cancelled" || finish=="aborted") ? .cancelled : .done
            let input=sqlite3_column_type(stmt,7)==SQLITE_INTEGER ? Int(sqlite3_column_int64(stmt,7)):0
            let output=sqlite3_column_type(stmt,8)==SQLITE_INTEGER ? Int(sqlite3_column_int64(stmt,8)):0
            let read=sqlite3_column_type(stmt,9)==SQLITE_INTEGER ? Int(sqlite3_column_int64(stmt,9)):0
            let write=sqlite3_column_type(stmt,10)==SQLITE_INTEGER ? Int(sqlite3_column_int64(stmt,10)):0
            let stated=sqlite3_column_type(stmt,11)==SQLITE_INTEGER ? Int(sqlite3_column_int64(stmt,11)):0
            let total=stated>0 ? stated:(input+output+read+write)
            let modelID=row.text(12)
            let explicitLimit=row.number(13)
            let ctx=TurnContext.resolve([:],used:total>0 ? total:nil,model:modelID,explicitLimit:explicitLimit)
            let span=start.flatMap{s in completed.map{$0.timeIntervalSince(s)}}.flatMap{$0>=0.2 && $0<=300 ? $0:nil}
            var outputs=[ProviderTurn.Output]()
            if output>0,now.timeIntervalSince(at)<10 {
                outputs.append(.init(id:"oc:\(id)",at:at,count:output,duration:span))
            }
            out.append(ProviderTurn(provider:.opencode,id:"opencode:"+id,start:start,at:at,state:state,
                                    tokens:total>0 ? total:nil,outputs:outputs,
                                    contextUsed:ctx?.used,contextLimit:ctx?.limit))
        }
        return out
    }

    private static func regular(_ url:URL)->Bool {
        var info=stat()
        return url.isFileURL && lstat(url.path,&info)==0 && info.st_mode & S_IFMT == S_IFREG &&
            url.resolvingSymlinksInPath().path==url.path
    }

    // Only fixed SQL statements against local read-only handles. Bound both
    // lock waits and VM work if the client's indexes or schema have changed.
    private final class Store {
        let db:OpaquePointer
        private var budget=1500
        init?(_ file:URL) {
            guard regular(file) else {return nil}
            var raw:OpaquePointer?
            let flags=SQLITE_OPEN_READONLY|SQLITE_OPEN_NOMUTEX|SQLITE_OPEN_NOFOLLOW
            guard sqlite3_open_v2(file.path,&raw,flags,nil)==SQLITE_OK,let raw else {
                sqlite3_close(raw);return nil
            }
            db=raw
            sqlite3_busy_timeout(db,45)
            sqlite3_exec(db,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON",nil,nil,nil)
            sqlite3_progress_handler(db,1000,{context in
                let store=Unmanaged<Store>.fromOpaque(context!).takeUnretainedValue()
                store.budget-=1
                return store.budget>0 ? 0:1
            },Unmanaged.passUnretained(self).toOpaque())
        }
        deinit {
            sqlite3_progress_handler(db,0,nil,nil)
            sqlite3_close(db)
        }
        // Column names and table names come only from the fixed lists below.
        func has(_ table:String,_ column:String)->Bool {
            var raw:OpaquePointer?
            defer {sqlite3_finalize(raw)}
            return sqlite3_prepare_v2(db,"SELECT \(column) FROM \(table) LIMIT 0",-1,&raw,nil)==SQLITE_OK
        }
        func rows(_ sql:String,at:Date,keys:[String]=[],_ use:(Row)->Void) {
            var raw:OpaquePointer?
            guard sqlite3_prepare_v2(db,sql,-1,&raw,nil)==SQLITE_OK,let stmt=raw else {return}
            defer {sqlite3_finalize(stmt)}
            guard sqlite3_bind_int64(stmt,1,Int64(at.timeIntervalSince1970*1000))==SQLITE_OK else {return}
            let transient=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
            for (i,key) in keys.enumerated() {
                guard sqlite3_bind_text(stmt,Int32(i+2),key,-1,transient)==SQLITE_OK else {return}
            }
            while sqlite3_step(stmt)==SQLITE_ROW {use(Row(stmt:stmt))}
        }
    }

    private struct Row {
        let stmt:OpaquePointer
        func text(_ index:Int32)->String? {
            guard sqlite3_column_type(stmt,index)==SQLITE_TEXT,
                  (1...256).contains(sqlite3_column_bytes(stmt,index)),
                  let bytes=sqlite3_column_text(stmt,index),
                  let s=String(validatingUTF8:UnsafeRawPointer(bytes).assumingMemoryBound(to:CChar.self)),
                  s.utf8.count==sqlite3_column_bytes(stmt,index) else {return nil}
            return s
        }
        func number(_ index:Int32)->Int? {
            guard sqlite3_column_type(stmt,index)==SQLITE_INTEGER else {return nil}
            return Int(sqlite3_column_int64(stmt,index))
        }
        func time(_ index:Int32)->Date? {
            guard let ms=number(index),(946684800000...4102444800000).contains(ms) else {return nil}
            return Date(timeIntervalSince1970:Double(ms)/1000)
        }
    }

    static func buddyContext(_ file:URL,session:String)->TurnContext? {
        guard let db=Store(file),session.utf8.count<=512 else {return nil}
        var value:TurnContext?
        db.rows("SELECT used,size FROM session_usage WHERE session_id=?2 AND used>=?1 LIMIT 1",
                at:Date(timeIntervalSince1970:0),keys:[session]) {row in
            value=TurnContext(row.number(0),row.number(1))
        }
        return value
    }

    // The catalog denotes whole Antigravity conversations, unlike individual
    // planner steps. An idle catalog with outstanding work is not a completion.
    struct GravityStatus {
        let session:String,start:Date,at:Date,done:Bool
    }
    static func gravity(_ file:URL,since:Date,now:Date)->[GravityStatus] {
        guard file.lastPathComponent=="conversation_summaries.db",let db=Store(file) else {return []}
        let ignored=["parent_conversation_id","agent_name"].filter{db.has("conversation_summaries",$0)}
            .map{" AND COALESCE("+$0+",'')=''"}.joined()
        var rows=[GravityStatus]()
        db.rows("""
            SELECT conversation_id,status,not_fully_idle,
                   CAST(ROUND((julianday(last_user_input_time)-2440587.5)*86400000) AS INTEGER),
                   CAST(ROUND((julianday(last_modified_time)-2440587.5)*86400000) AS INTEGER)
              FROM conversation_summaries
             WHERE last_modified_time>=date(?1/1000,'unixepoch','-1 day') \(ignored)
             ORDER BY last_modified_time DESC LIMIT 48
            """,at:since) {row in
            guard let id=row.text(0),UUID(uuidString:id) != nil,let start=row.time(3),
                  let at=row.time(4),at>=start,at>since,at.timeIntervalSince(now)<=2 else {return}
            let status=row.text(1),idle=status=="CASCADE_RUN_STATUS_IDLE" && row.number(2)==0
            guard idle || status=="CASCADE_RUN_STATUS_RUNNING" else {return}
            rows.append(GravityStatus(session:id,start:start,at:at,done:idle))
        }
        return rows
    }

    // ZCode's turn_usage is the whole user turn. model_usage, tool_usage and
    // generic "permission" rows describe individual calls or saved rules.
    private static func zcode(_ db:Store,since:Date,now:Date)->[ProviderTurn] {
        let interactive=db.has("session","task_type") ? " AND s.task_type='interactive'":""
        let active=db.has("session","time_deleted") ? " AND s.time_deleted IS NULL":""
        let cancelled=db.has("turn_usage","cancelled_by_user") ? "t.cancelled_by_user":"0"
        let sql="""
        SELECT t.session_id,t.turn_id,t.status,t.started_at,t.completed_at,t.computed_total_tokens,\(cancelled)
          FROM turn_usage AS t JOIN session AS s ON s.id=t.session_id
         WHERE s.parent_id IS NULL \(interactive) \(active)
           AND (t.started_at>=?1 OR t.completed_at>=?1)
         ORDER BY t.started_at DESC LIMIT 64
        """
        var out=[ProviderTurn]()
        db.rows(sql,at:since) {row in
            guard let session=row.text(0),let turn=row.text(1),let start=row.time(3) else {return}
            let state:ProviderTurn.State
            switch row.text(2) {
            case "running":state = .running
            case "cancelled":state = .cancelled
            case "completed":state = row.number(6)==1 ? .cancelled:.done
            case "error":state = row.number(6)==1 ? .cancelled:.failed
            default:return
            }
            guard let at=state.ended ? row.time(4):start, at>=start else {return}
            let total=row.number(5).flatMap{(1...1_000_000_000_000).contains($0) ? $0:nil}
            out.append(.init(provider:.glm,id:session+"#"+turn,start:start,at:at,state:state,tokens:total))
        }
        guard !out.isEmpty else {return out}
        // Only a completed model call tied to the same interactive session
        // and turn can supply an output sample. Older schemas stay empty.
        var outputs=[String:[ProviderTurn.Output]]()
        var contexts=[String:TurnContext]()
        let hasModel=db.has("model_usage","model_id")
        let hasInput=db.has("model_usage","input_tokens")
        let hasCacheRead=db.has("model_usage","cache_read_input_tokens")
        let hasCacheCreate=db.has("model_usage","cache_creation_input_tokens")
        let extraCols=(hasModel ? ",model_id":",NULL")+(hasInput ? ",input_tokens":",NULL") +
            (hasCacheRead ? ",cache_read_input_tokens":",NULL")+(hasCacheCreate ? ",cache_creation_input_tokens":",NULL")
        db.rows("""
            SELECT CAST(id AS TEXT),session_id,turn_id,completed_at,output_tokens\(extraCols)
              FROM model_usage WHERE completed_at>=?1 AND output_tokens>0
             ORDER BY completed_at DESC LIMIT 64
            """,at:max(since,now.addingTimeInterval(-1800))) {row in
            guard let id=row.text(0),let session=row.text(1),let turn=row.text(2),
                  let at=row.time(3),at<=now,let n=row.number(4) else {return}
            let key=session+"#"+turn
            if now.timeIntervalSince(at)<10 {
                outputs[key,default:[]].append(.init(id:id,at:at,count:n))
            }
            if contexts[key]==nil,let model=row.text(5),let input=row.number(6) {
                let used=input+(row.number(7) ?? 0)+(row.number(8) ?? 0)+n
                if let ctx=TurnContext.resolve([:],used:used,model:model) {contexts[key]=ctx}
            }
        }
        for i in out.indices {
            let item=out[i]
            let matching=outputs[item.id] ?? []
            let ctx=contexts[item.id]
            guard !matching.isEmpty || ctx != nil else {continue}
            let start=item.start ?? item.at
            let samples=matching.filter{$0.at>=start && (!item.state.ended || $0.at<=item.at)}
            let updated=item.state.ended ? item.at:samples.first?.at ?? item.at
            out[i]=ProviderTurn(provider:.glm,id:item.id,start:item.start,at:updated,state:item.state,
                                tokens:item.tokens,outputs:samples,contextUsed:ctx?.used,contextLimit:ctx?.limit)
        }
        return out
    }

    // MiniMax v2 may keep the usage and questionnaire ledgers in separate
    // sibling files. Pick one source for each, never sum copies of a ledger.
    private static func mini(_ db:Store,file:URL,since:Date,now:Date)->[ProviderTurn] {
        let start=db.has("local_runtime_turn_ingress","accepted_at_ms") ? "t.accepted_at_ms":"NULL"
        let sql="""
        SELECT t.session_id,t.turn_id,t.status,\(start),t.completed_at_ms
          FROM local_runtime_sessions AS s JOIN local_runtime_turn_ingress AS t ON t.session_id=s.session_id
         WHERE s.parent_session_id IS NULL AND s.visibility<>'hidden'
           AND s.session_kind IN ('conversation','task') AND t.source IN ('turn','send','dispatcher')
           AND (t.status='accepted' OR t.completed_at_ms>=?1)
         ORDER BY s.updated_at_ms DESC LIMIT 64
        """
        var list=[(session:String,id:String,start:Date?,state:ProviderTurn.State,at:Date)]()
        db.rows(sql,at:since) {row in
            guard let session=row.text(0),let id=row.text(1) else {return}
            let state:ProviderTurn.State
            switch row.text(2) {
            case "accepted":state = .running
            case "completed":state = .done
            case "aborted":state = .cancelled
            case "failed":state = .failed
            default:return
            }
            let start=row.time(3)
            guard let at=state.ended ? row.time(4):start, at>=(start ?? .distantPast) else {return}
            list.append((session,id,start,state,at))
        }
        guard !list.isEmpty else {return []}
        let dir=file.deletingLastPathComponent()
        let runtime=file.lastPathComponent=="runtime-state.sqlite" ? db:Store(dir.appendingPathComponent("runtime-state.sqlite"))
        let usage=Store(dir.appendingPathComponent("usage-state.sqlite"))
        let readers=[db,runtime].compactMap{$0}
        let meter=([usage].compactMap{$0}+readers).first{$0.has("local_runtime_token_usage","turn_id")}
        let prompts=readers.first{$0.has("questionnaire_requests","response_mode")}
        let answered=prompts?.has("questionnaire_requests","answered_at")==true ? "answered_at":"NULL"
        var out=[ProviderTurn]()
        for turn in list {
            let from=turn.start ?? turn.at.addingTimeInterval(-86400)
            var tokens:Int?,request:String?,state=turn.state,at=turn.at
            var lastSample:Date?,outputs=[ProviderTurn.Output](),detail:TaskBreakdown?,ctx:TurnContext?
            meter?.rows("""
                SELECT SUM(input_tokens+output_tokens+cache_read_tokens+cache_write_tokens),MAX(ts),
                       SUM(output_tokens),SUM(cache_read_tokens),COUNT(*)
                  FROM local_runtime_token_usage
                 WHERE ts>=?1 AND session_id=?2 AND turn_id=?3
                """,at:from,keys:[turn.session,turn.id]) {row in
                if let n=row.number(0),(1...1_000_000_000_000).contains(n) {tokens=n}
                if let tokens,let output=row.number(2),(0...tokens).contains(output),let hit=row.number(3),
                   (0...tokens-output).contains(hit) {
                    detail=TaskBreakdown(input:tokens-output,output:output,hit:hit,miss:tokens-output-hit,calls:row.number(4))
                }
                lastSample=row.time(1)
            }
            if let lastSample,now.timeIntervalSince(lastSample)<1800,meter?.has("local_runtime_token_usage","model")==true {
                meter?.rows("""
                    SELECT model, input_tokens+output_tokens+cache_read_tokens+cache_write_tokens
                      FROM local_runtime_token_usage
                     WHERE ts>=?1 AND session_id=?2 AND turn_id=?3
                     ORDER BY ts DESC LIMIT 1
                    """,at:from,keys:[turn.session,turn.id]) {row in
                    if let model=row.text(0),let used=row.number(1) {
                        ctx=TurnContext.resolve([:],used:used,model:model)
                    }
                }
            }
            if let lastSample,now.timeIntervalSince(lastSample)<10 {
                // Only changed sessions with new usage need the 10s split.
                meter?.rows("""
                    SELECT ts,SUM(output_tokens) FROM local_runtime_token_usage
                     WHERE ts>=?1 AND session_id=?2 AND turn_id=?3
                     GROUP BY ts ORDER BY ts DESC LIMIT 32
                    """,at:max(from,now.addingTimeInterval(-10)),keys:[turn.session,turn.id]) {row in
                    guard let time=row.time(0),time<=now,let n=row.number(1),n>0 else {return}
                    outputs.append(.init(id:String(time.timeIntervalSince1970.bitPattern),at:time,count:n))
                }
            }
            if state == .running {
                prompts?.rows("""
                    SELECT request_id,status,created_at,COALESCE(\(answered),dismissed_at,injected_at)
                      FROM questionnaire_requests
                     WHERE session_id=?2 AND created_at>=?1 AND response_mode='sync'
                     ORDER BY (status='pending') DESC, created_at DESC LIMIT 1
                    """,at:turn.at,keys:[turn.session]) {row in
                    guard let key=row.text(0),let ask=row.time(2),ask>=turn.at,ask.timeIntervalSince(now)<=2 else {return}
                    if row.text(1)=="pending" {
                        state = .question;request=key;at=ask
                    } else if let end=row.time(3),end>=ask {at=end}
                }
            }
            if state == .running,let newest=outputs.first {at=max(at,newest.at)}
            out.append(.init(provider:.minimax,id:turn.session+"#"+turn.id,start:turn.start,
                             at:at,state:state,tokens:tokens,requestID:request,outputs:outputs,
                             contextUsed:ctx?.used,contextLimit:ctx?.limit,detail:detail))
        }
        return out
    }

    // Both the live observer and the usage index consume one bounded decode.
    // The returned snapshots contain no message content.
    struct HarnessHistory {
        var turns=[ProviderTurn]()
        var usage=[ProviderEvent]()
    }

    static func harnessHistory(_ file:URL,now:Date=Date())->HarnessHistory {
        let compressed=file.pathExtension=="zstd"
        let name=(compressed ? file.deletingPathExtension():file).lastPathComponent
        guard name=="session.jsonl" || (name.hasPrefix("session.v") && name.hasSuffix(".jsonl"))
        else {return .init()}
        let fd=open(file.path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {return .init()}
        let input=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? input.close()}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_mode & S_IFMT == S_IFREG,info.st_size>0,regular(file) else {return .init()}
        let size=Int(info.st_size),limit=1024*1024
        if compressed {return compressedTurns(file,input:input,stamp:info,now:now)}
        do {
            guard let header=try input.read(upToCount:min(size,64*1024)),var projection=initial(header) else {return .init()}
            let tail:Data
            if header.count==size {tail=header}
            else {
                try input.seek(toOffset:UInt64(max(0,size-limit)))
                guard let data=try input.read(upToCount:min(size,limit)) else {return .init()}
                tail=size>limit ? Data(data.drop(while:{$0 != 10})):data
            }
            return fold(file,tail:tail,now:now,projection:&projection)
        } catch {return .init()}
    }

    private enum Scope:Equatable {
        case root, legacy(Int), waitingForCut, fork, invalid
    }

    private struct Projection {
        var scope:Scope = .root
        var created:Date?
        var current:DSH?
        var done=[Int:ProviderTurn]()
        var usage=[Int:[ProviderEvent]]()
        var seq:Int?
    }

    private struct Cache {
        let inode:UInt64,size:Int,modified:timespec
        let boundary:SHA256.Digest
        let projection:Projection
        let events:HarnessHistory
        let refreshed:Date
    }
    private static let lock=NSLock()
    private static var files=[URL:Cache]()

    private static func decompress(_ input:Data,_ mode:Int)->Data? {
        guard !input.isEmpty,input.count<=1024*1024 else {return nil}
        var output=Data(count:2*1024*1024)
        let length=input.withUnsafeBytes { source in
            output.withUnsafeMutableBytes { destination in
                orbit_zstd_decode(source.bindMemory(to:UInt8.self).baseAddress,source.count,
                                  destination.bindMemory(to:UInt8.self).baseAddress,destination.count,Int32(mode))
            }
        }
        guard length>0 else {return nil}
        output.count=length
        return output
    }

    // Keep only counters, opaque wait identifiers and a boundary digest. On
    // an append, verify the prefix and decode only the newly committed frames.
    // An interrupted frame is retried at the same offset after the next write.
    private static func compressedTurns(_ file:URL,input:FileHandle,stamp:stat,now:Date)->HarnessHistory {
        lock.lock(); defer {lock.unlock()}
        let size=Int(stamp.st_size),limit=1024*1024
        func range(_ i:Int,_ count:Int)throws->Data {
            try input.seek(toOffset:UInt64(i))
            guard let data=try input.read(upToCount:count),data.count==count else {throw CocoaError(.fileReadUnknown)}
            return data
        }
        func signature(_ size:Int)throws->SHA256.Digest {
            let k=min(256,size)
            return try SHA256.hash(data:range(0,k)+range(size-k,k))
        }
        do {
            var projection=Projection()
            let tail:Data
            var old=files[file]
            if old?.inode != stamp.st_ino {old=nil}
            if let old,old.size==size,old.modified.tv_sec==stamp.st_mtimespec.tv_sec,
               old.modified.tv_nsec==stamp.st_mtimespec.tv_nsec {return old.events}
            if let old,size>old.size,size-old.size<=limit,try signature(old.size)==old.boundary,
               let bytes=decompress(try range(old.size,size-old.size),ORBIT_ZSTD_BATCH) {
                tail=bytes
                projection=old.projection
            } else {
                let bytes=try range(0,min(size,limit))
                if size<=limit,let all=decompress(bytes,ORBIT_ZSTD_BATCH) {
                    guard let initial=initial(all) else {return .init()}
                    projection=initial
                    tail=all
                } else {
                    guard let header=decompress(bytes,ORBIT_ZSTD_HEADER),let initial=initial(header),
                          let recent=decompress(size<=limit ? bytes:try range(size-limit,limit),ORBIT_ZSTD_TAIL)
                    else {return .init()}
                    projection=initial
                    tail=recent
                }
            }
            let events=fold(file,tail:tail,now:now,projection:&projection)
            if files.count>=12,let oldest=files.min(by:{$0.value.refreshed<$1.value.refreshed}) {files[oldest.key]=nil}
            files[file]=Cache(inode:stamp.st_ino,size:size,modified:stamp.st_mtimespec,boundary:try signature(size),
                              projection:projection,events:events,refreshed:now)
            return events
        } catch {return .init()}
    }

    private static func count(_ value:Any?)->Int? {
        guard let n=value as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),
              let i=n as? Int,(0...1_000_000_000_000).contains(i) else {return nil}
        return i
    }
    private static func identifier(_ value:Any?)->String? {
        guard let value=value as? String,(1...256).contains(value.utf8.count) else {return nil}
        return value
    }

    // One assistant settlement carries either a direct usage sample or the
    // last 'usage' chunk in a packed stream. Reasoning is included in output.
    private typealias Amount=(total:Int,output:Int,hit:Int?)
    private static func amount(_ data:JSON)->Amount? {
        var usage=data["usage"] as? JSON
        if usage==nil,let stream=data["stream"] as? [JSON] {
            for item in stream.reversed() where item["type"] as? String=="chunk" {
                guard let chunk=item["chunk"] as? JSON,chunk["type"] as? String=="usage" else {continue}
                usage=chunk["usage"] as? JSON
                break
            }
        }
        guard let usage,let input=count(usage["inputTokens"]),let output=count(usage["outputTokens"]) else {return nil}
        let read=count(usage["cacheReadTokens"]),write=count(usage["cacheWriteTokens"])
        if usage["cacheReadTokens"] != nil && read==nil || usage["cacheWriteTokens"] != nil && write==nil {return nil}
        let known=input+output+(read ?? 0)+(write ?? 0)
        if usage["totalTokens"] != nil {
            guard let total=count(usage["totalTokens"]),total>=known,
                  read==nil || write==nil || total==known else {return nil}
            // Harness can omit a zero cache-read field on a cold write.
            let hit=read ?? (write != nil && total==known ? 0:nil)
            return (total,output,hit)
        }
        // DSH's usage projection treats omitted cache buckets as zero.
        return (known,output,read ?? 0)
    }

    // A turn may switch providers. Only a matching source and model on the
    // settled message establish usage outside of a DeepSeek platform bill.
    private static func externalModel(_ data:JSON)->Bool {
        guard let message=data["message"] as? JSON,let source=message["source"] as? JSON,
              let provider=identifier(source["provider"])?.lowercased(),
              let model=identifier(source["model"])?.lowercased() else {return false}
        switch provider {
        case "openai":return model.hasPrefix("gpt-") || ["o1","o3","o4"].contains{model==$0 || model.hasPrefix($0+"-")}
        case "anthropic":return model.hasPrefix("claude-")
        case "google":return model.hasPrefix("gemini-")
        default:return false
        }
    }

    private struct Totals {
        var total=0,output=0
        var hit:Int?=0
        var at=Date.distantPast
        mutating func add(_ sample:Amount,at time:Date) {
            at=max(at,time)
            total+=sample.total
            output+=sample.output
            hit=hit.flatMap{prior in sample.hit.map{prior+$0}}
        }
        func event(_ key:String,external:Bool)->ProviderEvent? {
            guard total>0 else {return nil}
            return LocalUsageIndex.event("dsh",id:external ? key+"#external":key,at:at.timeIntervalSince1970,
                                         model:external ? "external":nil,input:total-output,output:output,read:hit)
        }
    }

    private struct DSH {
        let number:Int
        let start:Date
        var at:Date
        // A tool or approval can delay turn/end past the API settlement
        // hour. Keep one task total but align usage with the relay's hours.
        var total=0
        var local=[Date:Totals](),external=[Date:Totals]()
        var outputs=[ProviderTurn.Output]()
        var ordinal=0
        var context:TurnContext?
        var children=Set<String>()
        var detail:TaskBreakdown? {
            guard let tokens else {return nil}
            let all=Array(local.values)+Array(external.values)
            let out=all.reduce(0){$0+$1.output}
            let hit=all.allSatisfy{$0.hit != nil} ? all.reduce(0){$0+($1.hit ?? 0)}:nil
            return TaskBreakdown(input:tokens-out,output:out,hit:hit,miss:hit.map{tokens-out-$0},calls:ordinal,
                                 children:children.isEmpty ? nil:children.count)
        }
        var complete=true
        // A step can report a corrected usage snapshot before a retry.
        // Keep only the last sample, including its route and settlement time.
        var latest:(step:Int?,amount:Amount?,time:Date,external:Bool)?
        mutating func settle(now:Date) {
            guard let item=latest else {return}
            latest=nil
            guard let usage=item.amount,usage.total<=1_000_000_000_000-total,
                  let hour=Calendar.current.dateInterval(of:.hour,for:item.time)?.start else {
                complete=false
                return
            }
            total+=usage.total
            ordinal+=1
            if !item.external,usage.output>0,now.timeIntervalSince(item.time)<10 {
                let id="\(item.step ?? -1):\(ordinal)"
                outputs.append(.init(id:id,at:item.time,count:usage.output))
                if outputs.count>32 {outputs.removeFirst()}
            }
            if item.external {external[hour,default:Totals()].add(usage,at:item.time)}
            else {local[hour,default:Totals()].add(usage,at:item.time)}
        }
        var pending=[(key:String,state:ProviderTurn.State)]()
        var state:ProviderTurn.State {pending.last?.state ?? .running}
        mutating func ask(_ id:String,_ kind:ProviderTurn.State,_ time:Date) {
            guard pending.count<64,!pending.contains(where:{$0.key==id && $0.state==kind}) else {return}
            pending.append((id,kind))
            at=time
        }
        mutating func resolve(_ id:String,_ kind:ProviderTurn.State,_ time:Date) {
            guard let i=pending.firstIndex(where:{$0.key==id && $0.state==kind}) else {return}
            pending.remove(at:i)
            at=time
        }
        var tokens:Int? {complete && total>0 ? total:nil}
        func usage(_ session:String)->[ProviderEvent]? {
            guard tokens != nil else {return nil}
            let prefix=session+"#"+String(number)+"#"
            func events(_ hours:[Date:Totals],external:Bool)->[ProviderEvent] {
                hours.compactMap { hour,totals in
                    totals.event(prefix+String(Int(hour.timeIntervalSince1970)),external:external)
                }
            }
            return events(local,external:false)+events(external,external:true)
        }
    }

    // Forks can retain a parent ID, including old ordinary forks. Only
    // depth-zero sessions with a verifiable inherited cut can contribute.
    private static func initial(_ header:Data)->Projection? {
        let first=Data(header.prefix(64*1024).prefix(while:{$0 != 10}))
        guard let metadata=dict(first),metadata["type"] as? String=="session",
              count(metadata["delegationDepth"])==0 else {return nil}
        if let origin=metadata["origin"],!["side","rewind"].contains(origin as? String ?? "") {return nil}
        let parent=metadata["parentSession"]
        let standalone=parent==nil || parent is NSNull
        guard standalone || identifier(parent) != nil else {return nil}
        if let version=count(metadata["version"]),version<2,metadata["isSeeded"]==nil {
            guard let cut=count(metadata["seedLength"] ?? 0) else {return nil}
            if cut>0 {return Projection(scope:.legacy(cut),created:unix(metadata["createdAt"]))}
        } else {
            guard metadata["seedLength"]==nil,let seeded=metadata["isSeeded"] as? NSNumber,
                  CFGetTypeID(seeded)==CFBooleanGetTypeID() else {return nil}
            if seeded.boolValue {return Projection(scope:.waitingForCut,created:unix(metadata["createdAt"]))}
        }
        return standalone ? Projection():nil
    }
    static func harness(_ file:URL,header:Data,tail:Data,now:Date)->[ProviderTurn] {
        guard initial(header)?.scope == .root,tail.count<=2*1024*1024 else {return []}
        var projection=Projection()
        return fold(file,tail:tail,now:now,projection:&projection).turns
    }
    private static func fold(_ file:URL,tail:Data,now:Date,projection:inout Projection)->HarnessHistory {
        let prefix=file.deletingLastPathComponent().path+"#"
        let session=file.deletingLastPathComponent().lastPathComponent
        var current=projection.current
        var done=projection.done
        let branch=projection.scope != .root
        if projection.scope == .invalid {return .init()}
        func rejectFork()->HarnessHistory {
            projection=Projection(scope:.invalid)
            return .init()
        }
        for bytes in tail.split(separator:10).suffix(4096) {
            guard let event=dict(Data(bytes)),let kind=event["type"] as? String else {
                if branch {return rejectFork()}
                continue
            }
            if branch {
                if kind=="session" {continue}
                guard let seq=count(event["seq"]) else {return rejectFork()}
                if let previous=projection.seq {
                    if seq<=previous {continue}
                    guard seq==previous+1 else {return rejectFork()}
                }
                projection.seq=seq
                if case let .legacy(cut)=projection.scope {
                    if seq<cut {continue}
                } else {
                    // A nested fork copies earlier markers too. Every tagged
                    // cut resets all pending and settled work, even across
                    // appended Zstd frames. Ordinary resume markers do not.
                    if kind=="session/end-seed" {
                        guard let marker=event["data"] as? JSON else {return rejectFork()}
                        if let raw=marker["inherited"] {
                            guard let flag=raw as? NSNumber,CFGetTypeID(flag)==CFBooleanGetTypeID() else {return rejectFork()}
                            if flag.boolValue {
                                current=nil
                                done.removeAll()
                                projection.usage.removeAll()
                                projection.scope = .fork
                            }
                        }
                        continue
                    }
                    if projection.scope == .waitingForCut {continue}
                }
            }
            guard let data=event["data"] as? JSON,let time=unix(event["time"]),
                  time.timeIntervalSince1970>=946684800,time.timeIntervalSince(now)<=2 else {continue}
            // While a nested seed is being written an ancestor's marker can
            // temporarily be the last one. Pre-creation calls cannot be ours.
            if let created=projection.created,time<created {continue}
            if !branch,let seq=count(event["seq"]) {
                if let previous=projection.seq,seq<=previous {continue}
                projection.seq=seq
            }
            let n=count(data["turn"])
            switch kind {
            case "turn/start":
                guard let n,done[n]==nil,current?.number != n else {continue}
                current=DSH(number:n,start:time,at:time,context:TurnContext.read(data))
            case "turn/end":
                guard let n,done[n]==nil,let reason=data["reason"] as? JSON else {continue}
                let state:ProviderTurn.State
                switch reason["kind"] as? String {
                case "completed":state = .done
                case "aborted":state = .cancelled
                case "error","blocked","max-tokens":state = .failed
                default:if n==current?.number {current=nil};continue
                }
                var turn=current?.number==n ? current:nil
                guard time>=(turn?.start ?? .distantPast) else {continue}
                turn?.settle(now:now)
                done[n]=ProviderTurn(provider:.deepseek,id:prefix+String(n),start:turn?.start,at:time,
                    state:state,tokens:turn?.tokens,outputs:turn?.outputs ?? [],
                    contextUsed:turn?.context?.used,contextLimit:turn?.context?.limit,detail:turn?.detail)
                projection.usage[n]=turn?.usage(session)
                if turn != nil {current=nil}
            default:
                guard var turn=current,n==nil || n==turn.number,time>=turn.start else {continue}
                let message=data["message"] as? JSON
                if let ctx=TurnContext.read(data) ?? TurnContext.read(data["usage"] as? JSON ?? [:]) ??
                    TurnContext.read(message ?? [:]) ?? TurnContext.read(message?["usage"] as? JSON ?? [:]) {turn.context=ctx}
                switch kind {
                case "assistant/message","assistant/attempt":
                    guard n==turn.number else {continue}
                    let step=count(data["step"])
                    if step==nil || step != turn.latest?.step {turn.settle(now:now)}
                    let sample=amount(data)
                    // A follow-up without usage cannot erase a measured step.
                    if sample != nil || turn.latest==nil {
                        turn.latest=(step,sample,time,externalModel(data))
                    }
                    if sample != nil,kind=="assistant/attempt",let stream=data["stream"] as? [JSON],
                       stream.contains(where:{$0["type"] as? String=="chunk" && ($0["chunk"] as? JSON)?["type"] as? String=="finish"}) {
                        turn.settle(now:now)
                    }
                    if !turn.state.waiting {turn.at=time}
                case "llm/retry-started":
                    if n==turn.number,let step=count(data["step"]),step==turn.latest?.step {turn.settle(now:now)}
                case "approval/asked":
                    if let id=identifier(data["id"]) {turn.ask(id,.permission,time)}
                case "approval/decided":
                    if let id=identifier(data["id"]) {turn.resolve(id,.permission,time)}
                case "tool/call":
                    if let name=data["name"] as? String,["delegate","spawn_agent","task","subagent"].contains(name),
                       let id=identifier(data["callId"]) {turn.children.insert(id)}
                    if data["name"] as? String=="ask_user_question",let id=identifier(data["callId"]) {
                        turn.ask(id,.question,time)
                    }
                case "tool/result":
                    // A timed question can still receive a late reply, but its
                    // foreground wait has ended once the tool returns.
                    if let id=identifier((data["message"] as? JSON)?["toolCallId"]) {turn.resolve(id,.question,time)}
                case "user/message":
                    if let source=data["source"] as? JSON,source["kind"] as? String=="user-question-reply",
                       let id=identifier(source["callId"]) {turn.resolve(id,.question,time)}
                default:break
                }
                current=turn
            }
        }
        projection.current=current
        projection.done=Dictionary(uniqueKeysWithValues:done.sorted{$0.value.at<$1.value.at}.suffix(64).map{($0.key,$0.value)})
        projection.usage=projection.usage.filter{projection.done[$0.key] != nil}
        // Never feed inherited or child tasks into the notification path.
        if branch {return HarnessHistory(usage:projection.usage.values.flatMap{$0})}
        // Commit a copy for live display. The incremental reader must still
        // accept a replacement for this step in the next compressed frame.
        if var turn=current {
            turn.settle(now:now)
            done[turn.number]=ProviderTurn(provider:.deepseek,id:prefix+String(turn.number),start:turn.start,
                at:turn.at,state:turn.state,tokens:turn.tokens,requestID:turn.pending.last?.key,outputs:turn.outputs,
                contextUsed:turn.context?.used,contextLimit:turn.context?.limit,detail:turn.detail)
        }
        return HarnessHistory(turns:Array(done.values.sorted{$0.at<$1.at}.suffix(64)),usage:projection.usage.values.flatMap{$0})
    }
}
