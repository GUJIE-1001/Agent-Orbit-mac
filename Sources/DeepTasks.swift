import Foundation

// Only an explicitly tagged, local POST can participate. With a fixed
// "single" tag the user is asking for request-level notifications. Grouped
// tasks instead require the host to send both start and end signals.
struct DeepTaskReport {
    let tag:String
    let request:UUID
    let at:Date
    let state:ProviderTurn.State
    var usage:ProviderEvent?=nil
}

struct DeepTasks {
    private struct Group {
        var requests=Set<UUID>()
        var seen=Set<String>()
        var total=0
        var missing=false
    }
    private var groups=[String:Group]()
    private var single=[UUID:Date]()

    mutating func record(_ report:DeepTaskReport)->ProviderTurn? {
        let start=report.state == .running
        if report.tag=="single" {
            let time:Date
            if start {
                guard single.count<32,single[report.request]==nil else {return nil}
                single[report.request]=report.at
                time=report.at
            } else {
                guard let date=single.removeValue(forKey:report.request) else {return nil}
                time=date
            }
            return ProviderTurn(provider:.deepseek,id:report.request.uuidString,start:time,at:report.at,
                                state:report.state,tokens:report.usage?.total)
        }
        let key=ProviderTask.key(.deepseek,.hook,report.tag)
        guard var group=groups[key] else {return nil}
        if start {group.requests.insert(report.request)}
        else if group.requests.remove(report.request) != nil {
            if let event=report.usage,group.seen.count<4096 {
                if group.seen.insert(event.id).inserted {group.total+=event.total}
            } else {group.missing=true}
        }
        groups[key]=group
        return nil
    }
    mutating func correlate(_ turn:ProviderTurn)->ProviderTurn {
        guard turn.provider == .deepseek,turn.id != "single" else {return turn}
        let key=ProviderTask.key(.deepseek,.hook,turn.id)
        if turn.state == .running,groups[key]==nil,groups.count<128 {groups[key]=Group()}
        guard turn.state.ended,let group=groups.removeValue(forKey:key),!group.missing,
              group.requests.isEmpty,!group.seen.isEmpty,turn.tokens==nil else {return turn}
        var final=turn
        final.tokens=group.total
        return final
    }
    mutating func reset()->[ProviderTurn] {
        let rows=single.map{ProviderTurn(provider:.deepseek,id:$0.key.uuidString,start:$0.value,at:Date(),state:.cleared)}
        single=[:]
        groups=[:]
        return rows
    }
    mutating func expire(_ ids:Set<String>) {for id in ids {groups[id]=nil}}
}
