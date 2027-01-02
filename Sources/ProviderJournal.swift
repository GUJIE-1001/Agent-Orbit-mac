import Foundation
import CryptoKit

struct ProviderTask:Codable,Equatable {
    enum Source:String,Codable {case log,kimiWork,window,hook,request,browser}
    let provider:ProviderID
    let source:Source
    let id:String
    var start:Date?
    var at:Date
    let state:ProviderTurn.State
    var tokens:Int?
    let requestID:String?
    var detail:TaskBreakdown?=nil
    var buddyWork:Bool?=nil

    var name:String {
        if provider == .tencent,let buddyWork {return buddyWork ? "WorkBuddy":"CodeBuddy"}
        if source == .kimiWork {return "Kimi Work"}
        if source == .log {return provider.localName}
        return (source == .request || source == .hook) && provider == .deepseek ? "DeepSeek API":provider.name
    }
    var status:String {
        if source == .request {
            if state == .done {return tr("请求完成","Request complete")}
            if state == .failed {return tr("请求异常","Request failed")}
        }
        switch state {
        case .running:return tr("进行中","Running")
        case .permission:return tr("等待授权","Permission needed")
        case .question:return tr("等待回答","Waiting for your answer")
        case .done:return tr("任务完成","Task complete")
        case .failed:return tr("任务异常","Task failed")
        case .cancelled:return tr("已停止","Stopped")
        case .cleared:return ""
        }
    }

    static func digest(_ text:String)->String {
        Data(SHA256.hash(data:Data(text.utf8))).base64EncodedString()
    }
    static func key(_ provider:ProviderID,_ source:Source,_ id:String)->String {
        digest(provider.rawValue+"/"+source.rawValue+"/"+id)
    }
}

// One row per client turn, independent of the usage chart and its billing
// ledger. A late usage update can enrich a terminal row but cannot reopen it.
final class ProviderJournal {
    private static let key="orbit.recentTurns"
    private let storage:UserDefaults?
    private(set) var recent=[ProviderTask]()
    private(set) var active=[ProviderTask]()
    private var windowIDs=[String:String]()
    private var acknowledged=Set<String>()
    private var modes=[ProviderID:ProviderMode]()
    init(storage:UserDefaults?=nil) {
        self.storage=storage
        if let data=storage?.data(forKey:Self.key) {restore(data)}
    }
    func restore(_ data:Data) {
        guard let rows=try? PropertyListDecoder().decode([ProviderTask].self,from:data) else {return}
        recent=Array(rows.filter{$0.state.ended}.prefix(32))
    }
    func encoded()->Data? {try? PropertyListEncoder().encode(recent)}
    private func save() {
        if let storage,let data=encoded() {storage.set(data,forKey:Self.key)}
    }
    var pendingItems:[ProviderTask] {active.filter{$0.state.waiting}}
    var pending:ProviderTask? {active.first{$0.state.waiting && !acknowledged.contains($0.id)}}
    func window(_ task:ProviderTask)->String? {windowIDs[task.id]}
    func acknowledge(_ task:ProviderTask) {
        if active.contains(task),task.state.waiting {acknowledged.insert(task.id)}
    }
    private func trim() {
        let keys=Set((active+recent).map(\.id))
        windowIDs=windowIDs.filter{keys.contains($0.key)}
        acknowledged.formIntersection(active.map(\.id))
    }
    @discardableResult
    func configure(_ next:[ProviderID:ProviderMode],now:Date=Date())->Set<String> {
        let removed=Set(active.filter{next[$0.provider]==nil ||
            ($0.source != .log && $0.source != .kimiWork && modes[$0.provider] != next[$0.provider]) ||
            now.timeIntervalSince($0.at)>86400}.map(\.id))
        active.removeAll{removed.contains($0.id)}
        let previous=recent.count
        recent.removeAll{next[$0.provider]==nil}
        modes=next
        trim()
        if previous != recent.count {save()}
        return removed
    }
    struct Change {
        let item:ProviderTask
        let notify:Bool
        let firstEnd:Bool
    }
    // Populate history separately from live delivery. Keep stable IDs so a
    // restart or a later write can fill a missing counter without a banner.
    @discardableResult
    func seed(_ turns:[ProviderTurn],source:ProviderTask.Source,before:Date)->Bool {
        let prior=recent
        let live=Set(active.map(\.id))
        for turn in turns where turn.state.ended && modes[turn.provider] != nil &&
            !turn.id.isEmpty && turn.at<before && turn.at.timeIntervalSince1970>=946684800 {
            let key=ProviderTask.key(turn.provider,source,turn.id)
            if live.contains(key) {continue}
            let count=turn.tokens.flatMap{(0...1_000_000_000_000).contains($0) ? $0:nil}
            if let i=recent.firstIndex(where:{$0.id==key}) {
                if recent[i].state==turn.state {
                    if recent[i].tokens==nil {recent[i].tokens=count}
                    if let count,recent[i].tokens==count,recent[i].detail==nil {recent[i].detail=turn.detail}
                }
                continue
            }
            recent.append(ProviderTask(provider:turn.provider,source:source,id:key,
                start:turn.start.flatMap{$0<=turn.at ? $0:nil},at:turn.at,state:turn.state,tokens:count,requestID:nil,detail:turn.detail,
                buddyWork:turn.provider == .tencent && source == .log ? turn.id.hasPrefix("workbuddy#"):nil))
        }
        recent.sort{$0.at>$1.at}
        if recent.count>32 {recent.removeLast(recent.count-32)}
        guard prior != recent else {return false}
        trim()
        save()
        return true
    }
    func apply(_ turn:ProviderTurn,source:ProviderTask.Source,now:Date=Date())->Change? {
        guard modes[turn.provider] != nil,!turn.id.isEmpty,turn.at<=now.addingTimeInterval(3),
              now.timeIntervalSince(turn.at)<=86400 else {return nil}
        let id=ProviderTask.key(turn.provider,source,turn.id)
        let count=turn.tokens.flatMap{(0...1_000_000_000_000).contains($0) ? $0:nil}
        let start=turn.start.flatMap{$0<=turn.at ? $0:nil}
        if let i=recent.firstIndex(where:{$0.id==id}) {
            guard turn.state==recent[i].state else {return nil}
            let prior=recent[i]
            if let count,count>(prior.tokens ?? -1) {recent[i].tokens=count;recent[i].detail=turn.detail}
            if count==recent[i].tokens,let detail=turn.detail {recent[i].detail=detail}
            if prior.start==nil {recent[i].start=start}
            guard prior != recent[i] else {return nil}
            save()
            return Change(item:recent[i],notify:false,firstEnd:false)
        }
        let prior=active.first{$0.id==id}
        guard turn.at >= (prior?.at ?? .distantPast) else {return nil}
        let request=turn.state.waiting ? turn.requestID.map(ProviderTask.digest):nil
        let item=ProviderTask(provider:turn.provider,source:source,id:id,start:start ?? prior?.start,
                              at:turn.at,state:turn.state,tokens:count,requestID:request,detail:turn.detail,
                              buddyWork:turn.provider == .tencent && source == .log ? turn.id.hasPrefix("workbuddy#"):nil)
        let same=prior?.state==item.state && prior?.requestID==request
        guard prior != item,prior != nil || item.state != .cleared else {return nil}
        if !item.state.ended && item.state != .cleared && prior==nil && active.count>=128 {return nil}
        if source == .window || source == .browser {windowIDs[id]=turn.id}
        if !same {acknowledged.remove(id)}
        active.removeAll{$0.id==id}
        if item.state.ended {
            recent.insert(item,at:0)
            recent.sort{$0.at>$1.at}
            recent=Array(recent.prefix(32))
            save()
        } else if item.state != .cleared {
            active.insert(item,at:0)
        }
        trim()
        let notify=item.state == .done || item.state == .failed || (item.state.waiting && !same)
        return Change(item:item,notify:notify,firstEnd:item.state.ended)
    }
}
