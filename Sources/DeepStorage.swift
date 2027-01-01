import Foundation
import SQLite3

// Serialize on ProviderHub.io. Only hashed identifiers, timestamps and usage
// counters are persisted. Old platform totals are read only, unless the user clears all usage.
struct DeepStorage {
    let path:URL
    enum Failure:Error {case io}
    private let transient=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    private func prepare(_ db:OpaquePointer,_ sql:String)throws->OpaquePointer {
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil)==SQLITE_OK,let stmt else {throw Failure.io}
        return stmt
    }
    private func open<T>(write:Bool=false,_ action:(OpaquePointer)throws->T)throws->T {
        if write {try fm.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
        var db:OpaquePointer?
        let flags=(write ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY) | SQLITE_OPEN_NOFOLLOW
        guard sqlite3_open_v2(path.path,&db,flags,nil)==SQLITE_OK,let db else {
            sqlite3_close(db);throw Failure.io
        }
        defer {sqlite3_close(db)}
        sqlite3_busy_timeout(db,1200)
        guard sqlite3_exec(db,"PRAGMA trusted_schema=OFF",nil,nil,nil)==SQLITE_OK else {throw Failure.io}
        if write {
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:path.path)
            let sql="CREATE TABLE IF NOT EXISTS samples(id TEXT PRIMARY KEY, statement INTEGER NOT NULL, usage BLOB NOT NULL)"
            guard sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK else {throw Failure.io}
        }
        return try action(db)
    }
    func read()throws->(DeepLedger,[ProviderEvent]) {
        try open { db in
            let stmt=try prepare(db,"SELECT statement,usage FROM samples")
            defer {sqlite3_finalize(stmt)}
            let decoder=PropertyListDecoder()
            var ledger=DeepLedger(),statement=[ProviderEvent]()
            while true {
                switch sqlite3_step(stmt) {
                case SQLITE_DONE:return (ledger,statement)
                case SQLITE_ROW:
                    let count=Int(sqlite3_column_bytes(stmt,1))
                    guard count<=4096,let pointer=sqlite3_column_blob(stmt,1),
                          let event=try? decoder.decode(ProviderEvent.self,from:Data(bytes:pointer,count:count)),event.usable else {continue}
                    if sqlite3_column_int(stmt,0)==1 {statement.append(event)} else {_=ledger.insert(event)}
                default:throw Failure.io
                }
            }
        }
    }
    func save(_ items:[ProviderEvent],statement:Bool=false,clear:Bool=false)throws {
        try open(write:true) {db in
            let sql="BEGIN IMMEDIATE;"+(clear ? "DELETE FROM samples; DROP TABLE IF EXISTS cloudDays; DROP TABLE IF EXISTS cloudSync":statement ? "DELETE FROM samples WHERE statement=1":"")
            guard sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK else {throw Failure.io}
            let stmt=try prepare(db,"INSERT OR IGNORE INTO samples VALUES(?,?,?)")
            defer {sqlite3_finalize(stmt)}
            let encoder=PropertyListEncoder()
            for var event in items where event.usable && event.id.hasPrefix(statement ? "statement:":"deepseek:") {
                event.model=nil
                let encoded=try encoder.encode(event)
                sqlite3_reset(stmt)
                guard sqlite3_bind_text(stmt,1,event.id,-1,transient)==SQLITE_OK,
                      sqlite3_bind_int(stmt,2,statement ? 1:0)==SQLITE_OK,
                      encoded.withUnsafeBytes({sqlite3_bind_blob(stmt,3,$0.baseAddress,Int32($0.count),transient)})==SQLITE_OK,
                      sqlite3_step(stmt)==SQLITE_DONE else {throw Failure.io}
            }
            guard sqlite3_exec(db,"COMMIT",nil,nil,nil)==SQLITE_OK else {throw Failure.io}
        }
    }

    // Calendar days retain their billing date if the Mac's time zone changes.
    private func dayID(_ day:Int)->String {
        String(format:"statement:d:%04d-%02d-%02d",day/10000,day/100%100,day%100)
    }
    private func validCounters(_ row:ProviderEvent)->Bool {
        guard (0...1_000_000_000_000).contains(row.total),
              [row.input,row.output,row.hit,row.miss].compactMap({$0}).allSatisfy({ (0...row.total).contains($0) }),
              (row.hit==nil)==(row.miss==nil) else {return false}
        if let h=row.hit,let m=row.miss,h+m>row.total || h+m != row.input {return false}
        if let i=row.input,let o=row.output,i+o != row.total {return false}
        return true
    }
    func platformHistory()throws->(rows:[ProviderEvent],newest:Date)? {
        try open {db in
            guard sqlite3_exec(db,"BEGIN",nil,nil,nil)==SQLITE_OK else {throw Failure.io}
            defer {sqlite3_exec(db,"ROLLBACK",nil,nil,nil)}
            let schema=try prepare(db,"SELECT count(*) FROM sqlite_master WHERE type='table' AND name IN ('cloudSync','cloudDays')")
            defer {sqlite3_finalize(schema)}
            guard sqlite3_step(schema)==SQLITE_ROW else {throw Failure.io}
            guard sqlite3_column_int(schema,0)==2 else {return nil}
            let meta=try prepare(db,"SELECT newest FROM cloudSync WHERE slot=1")
            defer {sqlite3_finalize(meta)}
            let result=sqlite3_step(meta)
            if result==SQLITE_DONE {return nil}
            guard result==SQLITE_ROW else {throw Failure.io}
            let newest=Date(timeIntervalSinceReferenceDate:sqlite3_column_double(meta,0))
            guard (946684800...4294967295).contains(newest.timeIntervalSince1970) else {throw Failure.io}
            let stmt=try prepare(db,"SELECT day,total,input,output,hit,miss FROM cloudDays ORDER BY day")
            defer {sqlite3_finalize(stmt)}
            let cal=Calendar(identifier:.gregorian)
            func value(_ i:Int32)->Int? {sqlite3_column_type(stmt,i)==SQLITE_NULL ? nil:Int(sqlite3_column_int64(stmt,i))}
            var rows=[ProviderEvent]()
            while true {
                switch sqlite3_step(stmt) {
                case SQLITE_DONE:return (rows,newest)
                case SQLITE_ROW:
                    guard let d=value(0),(20000101...21001231).contains(d),let total=value(1),total>0,
                          let date=cal.date(from:DateComponents(year:d/10000,month:d/100%100,day:d%100)),
                          cal.component(.day,from:date)==d%100,cal.component(.month,from:date)==d/100%100 else {throw Failure.io}
                    let row=ProviderEvent(id:dayID(d),date:date,total:total,input:value(2),output:value(3),hit:value(4),miss:value(5))
                    guard validCounters(row) else {throw Failure.io}
                    rows.append(row)
                default:throw Failure.io
                }
            }
        }
    }
}
