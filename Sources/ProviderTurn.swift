import Foundation

// Ephemeral events from a single client turn. Only opaque identifiers and
// counters are retained in the recent-task journal.
struct ProviderTurn:Equatable {
    // Per-message output evidence is transient. A later turn/end or an
    // approval must never re-date a whole turn's usage into the live window.
    struct Output:Equatable {
        let id:String,at:Date,count:Int
        var duration:TimeInterval?=nil
    }
    enum State:String,Codable {
        case running, permission, question, done, failed, cancelled, cleared
        var waiting:Bool {self == .permission || self == .question}
        var ended:Bool {self == .done || self == .failed || self == .cancelled}
    }
    let provider:ProviderID
    let id:String
    let start:Date?
    let at:Date
    let state:State
    var tokens:Int?=nil
    var requestID:String?=nil
    var outputs=[Output]()
    var contextUsed:Int?=nil
    var contextLimit:Int?=nil
    var detail:TaskBreakdown?=nil
}

// Small numeric projection, never a request body. Child rows are informative
// and are not added into the parent's total or back into the usage ledger.
struct TaskBreakdown:Codable,Equatable {
    var input:Int?,output:Int?,hit:Int?,miss:Int?
    var calls:Int?,children:Int?
    var rate:Double? {
        guard let hit,let miss,hit>=0,miss>=0,hit<=1_000_000_000_000,miss<=1_000_000_000_000,hit+miss>0 else {return nil}
        return Double(hit)*100/Double(hit+miss)
    }
    static func summary<C:Collection>(_ rows:C,total:Int?,children:Int?=nil)->Self? where C.Element==ProviderEvent {
        guard !rows.isEmpty,let total,rows.reduce(0,{$0+$1.total})==total else {
            return children.map{Self(children:$0)}
        }
        func sum(_ key:KeyPath<ProviderEvent,Int?>)->Int? {
            var n=0
            for row in rows {
                guard let value=row[keyPath:key],(0...row.total).contains(value) else {return nil}
                n+=value
            }
            return n
        }
        return Self(input:sum(\.input),output:sum(\.output),hit:sum(\.hit),miss:sum(\.miss),calls:rows.count,children:children)
    }
}

// A context reading must be a matched pair from the same observation. A
// cumulative session total and an inferred model size cannot form a pair.
struct TurnContext {
    let used:Int,limit:Int
    init?(_ current:Any?,_ capacity:Any?) {
        guard let a=current as? NSNumber,let b=capacity as? NSNumber,
              CFGetTypeID(a) != CFBooleanGetTypeID(),CFGetTypeID(b) != CFBooleanGetTypeID(),
              let n=a as? Int,let size=b as? Int,(1...1_000_000_000).contains(size),(0...size).contains(n) else {return nil}
        used=n;limit=size
    }
    static func read(_ row:JSON)->Self? {
        let nested=row["context"] as? JSON
        return Self(row["contextTokensUsed"] ?? row["contextTokens"],row["contextWindowTokens"] ?? row["contextWindow"]) ??
            Self(row["context_tokens_used"] ?? row["context_tokens"],row["context_window_tokens"] ?? row["context_window"]) ??
            Self(row["currentTokens"] ?? row["current_tokens"],row["tokenLimit"] ?? row["token_limit"]) ??
            Self(nested?["used"],nested?["limit"] ?? nested?["size"])
    }
    static func resolve(_ row:JSON,extra:JSON?=nil,used:Int?,model:String?,explicitLimit:Int?=nil,dynamicLimit:Int?=nil)->Self? {
        if let direct=read(row) ?? extra.flatMap(read) {return direct}
        guard let used,used>0 else {return nil}
        let rowLimit=(row["contextWindowTokens"] ?? row["contextWindow"] ?? row["context_window_tokens"] ?? row["context_window"] ??
                      extra?["contextWindowTokens"] ?? extra?["contextWindow"] ?? extra?["context_window"]) as? Int
        guard let cap=ModelContextWindow.limit(for:model,explicit:explicitLimit ?? rowLimit,dynamic:dynamicLimit,used:used),
              used<=cap else {return nil}
        return Self(used,cap)
    }
}
