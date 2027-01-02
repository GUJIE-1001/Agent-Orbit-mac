import AppKit

enum ServiceCard:Hashable {
    case native(Agent)
    case provider(ProviderID)
    var name:String {
        switch self {
        case .native(let a):return a.rawValue
        case .provider(let id):return id.name
        }
    }
    var key:String {
        switch self {
        case .native(let a):return a.rawValue
        case .provider(let id):return id.rawValue
        }
    }
}

// One ordering for Home and the chart, independent of how each client is read.
// Keep the live tier separate from historical activity. Exit never erases usage.
final class ServiceList {
    var inventory=ServiceInventory()
    var connectedGemini=false
    var connectedAntigravity=false
    private var last=[String:Date]()
    private var focus=[ServiceCard:Date]()
    private(set) var cards=[ServiceCard]()
    var start=0, chartStart=0
    var frozen=false
    var visible:ArraySlice<ServiceCard> {cards.dropFirst(start).prefix(3)}
    var chartItems:ArraySlice<ServiceCard> {cards.dropFirst(chartStart).prefix(3)}
    var limit:Int {max(0,cards.count-3)}
    var native:Set<Agent> {Set(cards.compactMap{if case .native(let a)=$0 {return a};return nil})}
    private var persistent=false
    init() {
        #if VERIFY
        inventory.native=Set(Agent.allCases)
        cards=Agent.allCases.map(ServiceCard.native)
        #elseif !ORBIT_TASK_TEST
        persistent=true
        last=defaults.dictionary(forKey:"orbit.lastUse") as? [String:Date] ?? [:]
        #endif
    }
    func used(_ item:ServiceCard,at date:Date) {
        guard date.timeIntervalSinceNow < 300 && date > (last[item.key] ?? .distantPast) else {return}
        last[item.key]=date
        if persistent {defaults.set(last,forKey:"orbit.lastUse")}
    }
    func activated(_ item:ServiceCard) {focus[item]=Date()}
    @discardableResult
    func refresh(_ hub:ProviderHub,running:Set<ServiceCard>,working:[ServiceCard:Date])->Bool {
        var native=inventory.native
        if connectedGemini {native.insert(.gemini)}
        if connectedAntigravity {native.insert(.antigravity)}
        let owned=Agent.allCases.filter{native.contains($0)}.map(ServiceCard.native)
            + ProviderID.allCases.filter{id in
                !hub.hidden.contains(id) && (inventory.providers.contains(id) || hub.hasData(id))
            }.map(ServiceCard.provider)
        let ordered:[ServiceCard]
        if frozen {
            // Keep the current row under the pointer until the next open.
            ordered=cards.filter{owned.contains($0)}+owned.filter{!cards.contains($0)}
        } else {
            // A CLI, relay or browser turn can still be live with no desktop app.
            // Session timestamps from closed clients only rank historical cards.
            var rank=[(card:ServiceCard,tier:Int,at:Date)]()
            rank.reserveCapacity(owned.count)
            for item in owned {
                let tier:Int=working[item] != nil ? 2:(running.contains(item) ? 1:0)
                var latest=last[item.key] ?? .distantPast
                switch item {
                case .native(let a):
                    if let date=inventory.nativeActivity[a] {latest=max(latest,date)}
                case .provider(let id):
                    if let date=inventory.providerActivity[id] {latest=max(latest,date)}
                    if let date=hub.activity[id] {latest=max(latest,date)}
                }
                if let date=working[item] {latest=max(latest,date)}
                if tier>0,let date=focus[item] {latest=max(latest,date)}
                rank.append((item,tier,latest))
            }
            rank.sort {a,b in
                if a.tier != b.tier {return a.tier>b.tier}
                return a.at>b.at
            }
            ordered=rank.map{$0.card}
        }
        guard ordered != cards else {return false}
        cards=ordered
        start=min(start,limit)
        chartStart=min(chartStart,limit)
        return true
    }
    func reveal(_ item:ServiceCard?) {
        guard let item,let i=cards.firstIndex(of:item) else {chartStart=0;return}
        if i<chartStart || i>=chartStart+3 {chartStart=min(i,limit)}
    }
    func openHome() {start=0;frozen=false}
    func focusHome(_ card:ServiceCard) {
        guard let i=cards.firstIndex(of:card) else {return}
        start=min(i,limit)
        frozen=start>0
    }
}
