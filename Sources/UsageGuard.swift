import Foundation

// Main-thread consumer of existing observations. No timers, log discovery,
// client commands, or writes to the usage index.
final class UsageGuard {
    enum Rule:String,CaseIterable {
        case spike, context, quota, burn
        var standard:Setting {
            switch self {
            case .spike:return Setting(threshold:100_000)
            case .context:return Setting(threshold:85)
            case .quota:return Setting(enabled:true,threshold:10)
            case .burn:return Setting(threshold:50_000)
            }
        }
        fileprivate var key:String {"orbit.guard."+rawValue}
    }
    struct Setting:Codable,Equatable {
        var enabled=false
        var threshold:Int
        var cooldown=15
        var duration=3
        fileprivate func valid(for rule:Rule)->Bool {
            let percent=rule == .quota || rule == .context
            return threshold >= (rule == .quota ? 0:1) && threshold <= (percent ? 100:1_000_000_000)
                && (1...1440).contains(cooldown) && (1...60).contains(duration)
        }
    }
    struct Alert:Equatable {
        let service:ServiceCard,rule:Rule,value:Int
    }
    private struct Key:Hashable {
        let service:ServiceCard,id:String
    }
    private static var preferences:UserDefaults? {
        #if VERIFY
        return nil
        #else
        return .standard
        #endif
    }
    private let store:UserDefaults?
    private var settings=[Rule:Setting](),enabledSince=[Rule:Date]()
    private var alerts=[Rule:[ServiceCard:Date]]()
    private var turns=[Key:(at:Date,total:Int)](),pruneAt=Date.distantPast
    private var contexts=[ServiceCard:(at:Date,id:String,used:Int,size:Int)]()
    private var burning=[ServiceCard:Date]()
    private var lastQuota=[ServiceCard:Date](),quotaMarks=[ServiceCard:String]()
    private weak var monitor:OutputMonitor?
    var onAlert:((Alert)->Void)?
    var hasActivityRules:Bool {self[.spike].enabled || self[.context].enabled || self[.burn].enabled}

    init(store:UserDefaults?=UsageGuard.preferences,now:Date=Date()) {
        self.store=store
        for rule in Rule.allCases {
            enabledSince[rule]=now
            if let data=store?.data(forKey:rule.key),
               let value=try? PropertyListDecoder().decode(Setting.self,from:data),value.valid(for:rule) {
                settings[rule]=value
            }
        }
    }
    subscript(rule:Rule)->Setting {
        get {settings[rule] ?? rule.standard}
        set {
            guard newValue.valid(for:rule),newValue != self[rule] else {return}
            settings[rule]=newValue
            if let data=try? PropertyListEncoder().encode(newValue) {store?.set(data,forKey:rule.key)}
            enabledSince[rule]=Date()
            alerts[rule]=nil
            switch rule {
            case .spike:turns.removeAll()
            case .context:contexts.removeAll()
            case .burn:burning.removeAll()
            case .quota:lastQuota.removeAll();quotaMarks.removeAll()
            }
            updateConnection()
        }
    }
    func connect(_ output:OutputMonitor) {
        monitor?.activity=nil
        monitor?.collectTurns=false
        monitor=output
        updateConnection()
    }
    private func updateConnection() {
        monitor?.collectTurns=self[.spike].enabled
        guard hasActivityRules else {monitor?.activity=nil;return}
        monitor?.activity={ [weak self] in self?.observe($0) }
    }
    @discardableResult
    private func send(_ rule:Rule,_ card:ServiceCard,value:Int,now:Date)->Bool {
        if let prior=alerts[rule]?[card],now.timeIntervalSince(prior)<Double(self[rule].cooldown*60) {return false}
        alerts[rule,default:[:]][card]=now
        onAlert?(Alert(service:card,rule:rule,value:value))
        return true
    }

    // Only the controller can identify an actual five-hour limit. Preserve
    // native low/exhausted stamps across upgrades. Without a known reset a
    // recovery above threshold rearms the rule, never invent a reset time.
    func quota(_ card:ServiceCard,left:Int,reset:Date?,at:Date,now:Date=Date()) {
        let rule=self[.quota]
        guard rule.enabled,(0...100).contains(left),at>(enabledSince[.quota] ?? now),at<=now,
              now.timeIntervalSince(at)<300,at>(lastQuota[card] ?? .distantPast) else {return}
        var window="unknown"
        if let reset {
            guard reset>now,reset.timeIntervalSince1970<253_402_300_800 else {return}
            let seconds=Int(reset.timeIntervalSince1970)
            switch card {
            case .native:window=String(seconds)
            case .provider:window=String(seconds/300)
            }
        }
        lastQuota[card]=at
        guard left<=rule.threshold else {
            if reset==nil {quotaMarks[card]=nil}
            return
        }
        let key="alert-"+card.key+"-300"
        let old=quotaMarks[card] ?? (reset==nil ? nil:store?.string(forKey:key))
        let mark=window+"-"+String(left==0 ? 0:rule.threshold)
        guard old != mark,old != window+"-0",send(.quota,card,value:left,now:now) else {return}
        quotaMarks[card]=mark
        if reset != nil {store?.set(mark,forKey:key)}
    }

    private func observe(_ event:OutputMonitor.Activity) {
        let now=event.now
        let spike=self[.spike],context=self[.context],burn=self[.burn]
        if spike.enabled,now>=pruneAt {
            turns=turns.filter{now.timeIntervalSince($0.value.at)<7200}
            if turns.count>1024 {
                turns=Dictionary(uniqueKeysWithValues:turns.sorted{$0.value.at>$1.value.at}.prefix(768).map{($0.key,$0.value)})
            }
            pruneAt=now.addingTimeInterval(60)
        }
        var active=Set<ServiceCard>()
        for (row,delta) in event.additions {
            let card=row.source.guardService
            let at=row.originalDate ?? row.at
            if burn.enabled,at>(enabledSince[.burn] ?? now) {active.insert(card)}
            guard spike.enabled,at>(enabledSince[.spike] ?? now),delta>0 else {continue}
            // Only positive, non-replayed deltas from OutputWindow arrive
            // here. Missing turn boundaries fall back to the single request.
            let key=Key(service:card,id:row.turnID.map{"turn:"+$0} ?? "call:"+row.id)
            let previous=turns[key]?.total ?? 0
            guard turns.count<2048 || previous>0 else {continue}
            let total=row.turnID==nil ? min(row.count,previous+delta):previous+delta
            turns[key]=(now,max(previous,total))
            if previous<spike.threshold,total>=spike.threshold {send(.spike,card,value:total,now:now)}
        }
        if context.enabled {
            for row in event.contexts {
                let card=row.source.guardService
                guard (row.originalDate ?? row.at)>(enabledSince[.context] ?? now),
                      let used=row.contextUsed,let size=row.capacity,(1...1_000_000_000).contains(size),
                      (1...size).contains(used) else {continue}
                let prior=contexts[card]
                guard row.at>(prior?.at ?? .distantPast) else {continue}
                contexts[card]=(row.at,row.id,used,size)
                if prior?.id==row.id,prior?.used==used,prior?.size==size {continue}
                let percent=used*100/size
                if percent>=context.threshold {send(.context,card,value:percent,now:now)}
            }
        }
        guard burn.enabled else {return}
        for card in Set(burning.keys).union(active) {
            let source=card.signal
            if (event.before[source] ?? 0)<burn.threshold {burning[card]=nil}
            guard let value=event.minute[source],value>=burn.threshold else {burning[card]=nil;continue}
            guard active.contains(card) || event.expired else {continue}
            if let start=burning[card] {
                if now.timeIntervalSince(start)>=Double(burn.duration*60) {send(.burn,card,value:value,now:now)}
            } else if active.contains(card) {burning[card]=now}
        }
    }
}

private extension OutputWindow.Source {
    var guardService:ServiceCard {
        switch self {
        case .native(let agent):return .native(agent)
        case .provider(let id):return .provider(id)
        case .harness:return .provider(.deepseek)
        }
    }
}
