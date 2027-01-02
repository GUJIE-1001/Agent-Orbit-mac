import AppKit
import Security
import LocalAuthentication

enum ProviderMode:String,Codable {
    case plan, web, local
    var name:String {
        switch self {
        case .plan:return tr("套餐 / API","Plan / API")
        case .web:return tr("订阅网页","Web plan")
        case .local:return tr("本机记录","Local logs")
        }
    }
}

extension ProviderID {
    var name:String {
        switch self {
        case .grok:return "Grok"
        case .deepseek:return "DeepSeek"
        case .kimi:return "Kimi"
        case .minimax:return "MiniMax"
        case .glm:return tr("智谱 GLM","GLM")
        case .qwen:return tr("千问","Qwen")
        case .doubao:return tr("豆包","Doubao")
        case .tencent:return tr("腾讯 AI","Tencent AI")
        case .baidu:return tr("百度千帆","Qianfan")
        case .hermes:return "Hermes"
        case .openclaw:return "OpenClaw"
        case .opencode:return "OpenCode"
        case .cursor:return "Cursor"
        case .copilot:return "Copilot"
        case .workbuddy:return "WorkBuddy"
        }
    }
    var site:String {
        switch self {
        case .grok:return "https://grok.com/dashboard"
        case .deepseek:return "https://platform.deepseek.com/usage"
        case .kimi:return "https://www.kimi.com/"
        case .minimax:return "https://platform.minimax.cn/"
        case .glm:return "https://www.bigmodel.cn/"
        case .qwen:return "https://www.qianwen.com/"
        case .doubao:return "https://www.doubao.com/"
        case .tencent:return "https://console.cloud.tencent.com/"
        case .baidu:return "https://console.bce.baidu.com/"
        case .hermes:return "https://github.com/NousResearch/hermes-agent"
        case .openclaw:return "https://openclaw.ai/"
        case .opencode:return "https://opencode.ai/"
        case .cursor:return "https://cursor.com/dashboard"
        case .copilot:return "https://github.com/settings/copilot"
        case .workbuddy:return "https://www.workbuddy.ai/"
        }
    }
    var appNames:[String] {
        switch self {
        case .grok:return ["Grok","Grok Build"]
        case .deepseek:return ["DeepSeek","DeepSeek Harness"]
        case .kimi:return ["Kimi","Kimi Code","Kimi Work","Kimi Desktop","Kimi 智能助手"]
        case .minimax:return ["MiniMax","MiniMax Agent","MiniMax Code"]
        case .qwen:return ["Qwen","Qwen Code","千问","通义千问"]
        case .glm:return ["ZCode","智谱清言","Z.ai"]
        case .doubao:return ["豆包","Doubao"]
        case .tencent:return ["腾讯混元","Hunyuan","CodeBuddy","CodeBuddyIDE","CodeBuddy CN"]
        case .baidu:return ["百度千帆","Qianfan"]
        case .hermes:return ["Hermes","Hermes Agent"]
        case .openclaw:return ["OpenClaw"]
        case .opencode:return ["OpenCode","OpenCode Desktop"]
        case .cursor:return ["Cursor"]
        case .copilot:return ["GitHub Copilot"]
        case .workbuddy:return ["WorkBuddy","WorkBuddy AI"]
        }
    }
    var supportsKey:Bool {[Self.kimi,.glm,.deepseek,.minimax,.tencent,.workbuddy].contains(self)}
    var modes:[ProviderMode] {
        switch self {
        case .deepseek:return [.plan,.local]
        case .baidu:return [.web]
        case .doubao:return [.plan,.web]
        case .workbuddy:return [.plan,.local]
        case .hermes,.openclaw,.opencode,.cursor,.copilot:return [.local]
        default:return [.plan,.web,.local]
        }
    }
    var source:String {
        switch self {
        case .deepseek:return "DeepSeek API"
        case .grok:return "Grok Build · grok"
        case .kimi:return "Kimi Code"
        case .minimax:return "MiniMax · API / mmx"
        case .glm:return "GLM · Z.ai"
        case .qwen:return tr("百炼 · bl","Model Studio · bl")
        case .doubao:return tr("火山方舟 · arkcli","Volcengine · arkcli")
        case .tencent:return "TokenHub / CodeBuddy"
        case .baidu:return "Chrome"
        case .hermes:return "Hermes Agent"
        case .openclaw:return "OpenClaw"
        case .opencode:return "OpenCode"
        case .cursor:return "Cursor IDE / CLI"
        case .copilot:return "GitHub Copilot"
        case .workbuddy:return "WorkBuddy"
        }
    }
    var localName:String {
        switch self {
        case .deepseek:return "DeepSeek Harness"
        case .minimax:return "MiniMax Code"
        case .qwen:return "Qwen Code"
        case .glm:return "ZCode"
        case .grok:return "Grok Build"
        case .kimi:return "Kimi Code / Work"
        case .tencent:return "CodeBuddy"
        case .hermes:return "Hermes Agent"
        case .openclaw:return "OpenClaw"
        case .opencode:return "OpenCode"
        case .cursor:return "Cursor IDE / CLI"
        case .copilot:return "GitHub Copilot"
        case .workbuddy:return "WorkBuddy"
        default:return source
        }
    }
}

extension ProviderWindow {
    var auxiliary:Bool {unit=="MCP"}
    var label:String {
        if auxiliary {return "MCP"}
        if unit=="Credits" && minutes==0 {return tr("积分","Credits")}
        switch minutes {
        case 300:return tr("5 小时","5h")
        case 1440:return tr("每日","Daily")
        case 10080:return tr("每周","Weekly")
        case 40320...46080:return tr("每月","Monthly")
        default:return tr("本期","Period")
        }
    }
    var left:Double {max(0,100-usedPercent)}
    var remaining:String {
        if left>0 && left<1 {return "<1%"}
        if left>99 && left<100 {return ">99%"}
        return String(format:"%.0f%%",left)
    }
}
extension ProviderReading {
    var quotaWindows:[ProviderWindow] {validWindows.filter{!$0.auxiliary}}
    var validWindows:[ProviderWindow] {
        windows.filter{(0...100).contains($0.usedPercent) && ($0.reset.map{$0>Date()} ?? (-date.timeIntervalSinceNow<1800))}
    }
}

// Credentials never enter the preferences, metering database or shell.
enum ProviderKeys {
    private static func query(_ id:ProviderID)->[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"local.clearlove.AgentIsland.plan",
         kSecAttrAccount as String:id.rawValue]
    }
    static func read(_ id:ProviderID,interactive:Bool=false) throws -> PlanCredential? {
        var q=query(id)
        let context=LAContext()
        context.interactionNotAllowed = !interactive
        q[kSecUseAuthenticationContext as String]=context
        q[kSecReturnData as String]=true
        var item:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&item)
        if status==errSecItemNotFound {return nil}
        guard status==errSecSuccess,let d=item as? Data else {throw ProviderFailure.unauthorized}
        return try PlanCredential.decode(d,id:id)
    }
    static func save(_ value:String?,for id:ProviderID,lane:PlanLane)->Bool {
        var q=query(id)
        guard let value else {
            let code=SecItemDelete(q as CFDictionary)
            return code==errSecSuccess || code==errSecItemNotFound
        }
        guard PlanLane.choices(id).contains(lane),let bytes=PlanCredential(lane:lane,key:value).encode() else {return false}
        let data=[kSecValueData as String:bytes]
        let result=SecItemUpdate(q as CFDictionary,data as CFDictionary)
        guard result==errSecItemNotFound else {return result==errSecSuccess}
        q[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        q.merge(data,uniquingKeysWith:{_,v in v})
        return SecItemAdd(q as CFDictionary,nil)==errSecSuccess
    }
}

enum PlanPage {
    static func read(_ id:ProviderID)throws->ProviderReading {
        let tags:[ProviderID:UInt8]=[.grok:1,.kimi:3,.minimax:4,.glm:5,.qwen:6,.doubao:7,.tencent:8,.baidu:9]
        guard let tag=tags[id] else {throw ProviderFailure.unsupported}
        let seq=UInt32.random(in:1...UInt32.max)
        let raw=try UsageSocket().transact(tag,seq)
        guard raw["id"] as? UInt32 == seq else {throw ProviderFailure.invalidResponse}
        return try parse(raw,id:id)
    }
    static func parse(_ raw:JSON,id:ProviderID,now:Date=Date())throws->ProviderReading {
        guard raw["provider"] as? String==id.rawValue,let rows=raw["windows"] as? [JSON],rows.count<=4 else {throw ProviderFailure.unavailable}
        var windows=[ProviderWindow]()
        for row in rows {
            guard let period=row["minutes"] as? NSNumber, CFGetTypeID(period) != CFBooleanGetTypeID(),
                  let m=period as? Int,[0,300,1440,10080,43200].contains(m),
                  let n=row["usedPercent"] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),
                  (0...100).contains(n.doubleValue),!windows.contains(where:{$0.minutes==m}) else {continue}
            let d=unix(row["reset"])
            if row["reset"] != nil {guard let d,d>now,d.timeIntervalSince(now)<=Double((m==0 ? 43200:m)+4320)*60 else {continue}}
            var value=ProviderWindow(minutes:m,usedPercent:n.doubleValue,reset:d)
            if row["used"] != nil || row["total"] != nil || row["unit"] != nil {
                guard let used=row["used"] as? NSNumber,CFGetTypeID(used) != CFBooleanGetTypeID(),
                      let total=row["total"] as? NSNumber,CFGetTypeID(total) != CFBooleanGetTypeID(),
                      let u=used as? Int,let t=total as? Int,(1...1_000_000_000_000).contains(t),(0...t).contains(u),
                      let unit=row["unit"] as? String,["requests","messages","credits","tokens"].contains(unit),
                      abs(n.doubleValue-100*(Double(u)/Double(t)))<1e-6 else {continue}
                value.used=Double(u);value.total=Double(t);value.unit=unit
            }
            windows.append(value)
        }
        guard !windows.isEmpty else {throw ProviderFailure.invalidResponse}
        return .init(plan:"Web",windows:windows,date:now)
    }
}

// The ledger stores only hashed reply IDs, timestamps and counters. A unique
// reply ID unifies streamed, completed and reimported copies of a request.
struct DeepLedger {
    private(set) var rows=[String:ProviderEvent]()
    private(set) var hours=[Int:ProviderBucket]()
    mutating func insert(_ event:ProviderEvent)->Bool {
        guard event.usable,event.id.hasPrefix("deepseek:"),rows[event.id]==nil,
              let hour=Calendar.current.dateInterval(of:.hour,for:event.date)?.start else {return false}
        var sample=event
        sample.model=nil
        rows[event.id]=sample
        hours[Int(hour.timeIntervalSince1970),default:ProviderBucket()].add(sample)
        return true
    }
    static func parseFile(_ data:Data) -> [ProviderEvent] {
        guard data.count<=32*1024*1024 else {return []}
        var out=[ProviderEvent]()
        func append(_ item:JSON) {
            let response=item["response"] as? JSON ?? item
            guard let date=unix(response["created"] ?? response["created_at"] ?? item["timestamp"]),
                  let event=DeepSeek.parseUsage(item["type"]==nil ? response:item,date:date),event.usable else {return}
            out.append(event)
        }
        if let object=try? JSONSerialization.jsonObject(with:data) {
            if let row=object as? JSON {append(row)}
            else if let rows=object as? [JSON] {rows.forEach(append)}
        } else {
            for line in data.split(separator:10) where line.count<=2*1024*1024 {
                autoreleasepool {
                    let bytes=line.starts(with:"data:".utf8) ? line.dropFirst(5):line
                    if let row=dict(Data(bytes)) {append(row)}
                }
            }
        }
        return out
    }
}

final class ProviderHub {
    var changed:(()->Void)?
    var low:((ProviderID,ProviderWindow)->Void)?
    var selected:ProviderID = .deepseek
    private(set) var activity=[ProviderID:Date]()
    private(set) var hidden=Set<ProviderID>()
    private var verified=Set<ProviderID>()
    var sourcesChanged:(()->Void)?
    var liveOutput:((ProviderEvent)->Void)?
    var apiTask:((ProviderTurn)->Void)?
    var deepTasks=DeepTasks()
    var taskSources=Set<ProviderID>()
    var used:((ProviderID,Date)->Void)?
    var chartFilter:ProviderID?
    private(set) var pinned:ProviderID?
    private(set) var modes=[ProviderID:ProviderMode]()
    private(set) var readings=[ProviderID:ProviderReading]()
    private(set) var history=ProviderHistory()
    private(set) var problems=[ProviderID:ProviderFailure]()
    private(set) var busy=Set<ProviderID>()
    private(set) var metering=false, starting=false
    var message:String?
    var enabled:[ProviderID] {ProviderID.allCases.filter{modes[$0] != nil}}
    func hasData(_ id:ProviderID)->Bool {
        modes[id] != nil && (taskSources.contains(id) || verified.contains(id) || readings[id] != nil || history[id]?.isEmpty==false ||
            (id == .deepseek && (!platformHistory.isEmpty || (modes[id] == .plan && (hasStatement || metering || !ledger.rows.isEmpty)))))
    }
    private func observed(_ id:ProviderID,_ date:Date?) {
        if let date,date>(activity[id] ?? .distantPast) {
            activity[id]=date
            if persist {used?(id,date)}
        }
    }
    var active:ProviderID? {
        guard let name=NSWorkspace.shared.frontmostApplication?.localizedName else {return nil}
        return enabled.first{$0.appNames.contains(name)}
    }
    private var generations=[ProviderID:Int]()
    private var last=[ProviderID:Date]()
    private let io=DispatchQueue(label:"local.orbit.provider-files",qos:.utility)
    private let local=DispatchQueue(label:"local.orbit.local-history",qos:.utility)
    private let web=DispatchQueue(label:"local.orbit.plan-pages",qos:.utility)
    private let meter=DeepSeekMeter()
    private var ledger=DeepLedger()
    // Code logs are re-read by TokenIndex. They must never be copied into
    // the persistent relay ledger, or clearing that ledger would be confusing.
    private var code=[ProviderEvent]()
    private var codeIDs=Set<String>()
    private var extraCode=[Int:ProviderBucket]()
    private let storage=DeepStorage(path:fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Agent Island/usage-v3.sqlite"))
    private var statement=[Int:ProviderBucket]()
    private var external=[Int:ProviderBucket]()
    // Versions through build 24 may already have daily platform totals.
    // Keep them in the ledger without re-opening a session or requesting data.
    private var platformHistory=[Int:ProviderBucket]()
    private(set) var platformHistoryDate:Date?
    private var storageRevision=0
    private var relayRevision=0
    var harnessHistory:(([ProviderTurn])->Void)?
    var hasStatement:Bool {!statement.isEmpty}
    private var localHistory=ProviderHistory(),planHistory=ProviderHistory()
    private var work=[String:ProviderEvent]()
    private var workLog=[Int:ProviderBucket]()
    private var scanning=Set<ProviderID>(),dirty=Set<ProviderID>()
    private(set) var totals=[ProviderID:ProviderBucket]()
    private var spending=[ProviderID:PlanSpend]()
    private var desktopPlanExpiry=[ProviderID:DispatchWorkItem]()
    private var desktopPlans=[ProviderID:ProviderReading]()
    private var automatic=Set<ProviderID>()
    private var persist=true
    private var lastAlert=[String:String]()
    init() {
        #if VERIFY
        persist=false
        #endif
    }
    func start() {
        guard persist else {return}
        hidden=Set((defaults.stringArray(forKey:"orbit.hidden") ?? []).compactMap(ProviderID.init(rawValue:)))
        if let saved=defaults.dictionary(forKey:"orbit.sources") as? [String:String] {
            for (key,value) in saved {
                if let id=ProviderID(rawValue:key),let mode=ProviderMode(rawValue:value),id.modes.contains(mode) {modes[id]=mode}
            }
        }
        if let value=defaults.string(forKey:"orbit.pinned"),let id=ProviderID(rawValue:value),modes[id] != nil {pinned=id}
        for id in enabled where modes[id] == .plan {
            if let data=defaults.data(forKey:"orbit.spend."+id.rawValue) {
                spending[id]=try? JSONDecoder().decode(PlanSpend.self,from:data)
            }
        }
        if modes[.deepseek] != nil {restoreLedger()}
        if modes[.deepseek] == .plan && defaults.bool(forKey:"orbit.relay") {toggleMeter()}
        for id in enabled where id.modes.contains(.local) {refreshLocal(id)}
        refreshVisible()
    }
    // Local discovery never configures credentials, a relay or a web session.
    // Remember explicit choices only, so an uninstalled app stays gone.
    func discover(_ installed:Set<ProviderID>) {
        let eligible=installed.filter{$0.modes.contains(.local) && !hidden.contains($0)}
        let previous=automatic
        for id in automatic.subtracting(eligible) {
            modes[id]=nil
            automatic.remove(id)
            busy.remove(id)
            forget(id)
        }
        for id in eligible where modes[id]==nil {
            automatic.insert(id)
            modes[id] = .local
            if id == .deepseek && persist {restoreLedger()}
            refreshLocal(id)
        }
        if automatic != previous {
            if persist,let key=defaults.string(forKey:"orbit.pinned"),let id=ProviderID(rawValue:key),automatic.contains(id) {pinned=id}
            sourcesChanged?()
        }
    }
    private func forget(_ id:ProviderID) {
        clearSpend(id)
        clearDesktopPlan(id)
        verified.remove(id);readings[id]=nil
        if id == .deepseek {external=[:]}
        history[id]=nil;localHistory[id]=nil;planHistory[id]=nil;totals[id]=nil
        if id == .kimi {work.removeAll();workLog.removeAll()}
        activity[id]=nil;taskSources.remove(id)
        problems[id]=nil;last[id]=nil
        if pinned==id {pin(nil)}
        if chartFilter==id {chartFilter=nil}
    }
    func pin(_ id:ProviderID?) {
        pinned=id
        if persist {defaults.set(id?.rawValue,forKey:"orbit.pinned")}
        changed?()
    }

    func todayCost(_ id:ProviderID)->String? {
        guard modes[id] == .plan,verified.contains(id),
              let value=spending[id],value.currency==readings[id]?.currency else {return nil}
        return value.display()
    }
    private func recordSpend(_ id:ProviderID,_ reading:ProviderReading,scope:String) {
        guard let next=PlanSpend.observed(reading,scope:scope,previous:spending[id]) else {return}
        spending[id]=next
        if persist,let data=try? JSONEncoder().encode(next) {defaults.set(data,forKey:"orbit.spend."+id.rawValue)}
    }
    private func clearSpend(_ id:ProviderID) {
        spending[id]=nil
        if persist {defaults.removeObject(forKey:"orbit.spend."+id.rawValue)}
    }
    private func clearDesktopPlan(_ id:ProviderID) {
        desktopPlanExpiry.removeValue(forKey:id)?.cancel()
        desktopPlans[id]=nil
    }
    // Visible desktop controls belong to that desktop session. Never merge
    // them into a manually connected key, which may be a different account.
    func observePlan(_ id:ProviderID,_ reading:ProviderReading) {
        guard let mode=modes[id],mode != .web,!verified.contains(id),
              reading.balance != nil || !reading.quotaWindows.isEmpty else {return}
        if let prior=desktopPlans[id],prior.balance==reading.balance,prior.currency==reading.currency,
           prior.windows==reading.windows,reading.date.timeIntervalSince(prior.date)<60 {return}
        clearDesktopPlan(id)
        desktopPlans[id]=reading
        let expiry=DispatchWorkItem { [weak self] in
            guard let self,self.desktopPlans[id]?.date==reading.date else {return}
            self.desktopPlanExpiry[id]=nil
            self.desktopPlans[id]=nil
            guard self.readings[id]==reading else {return}
            self.readings[id]=nil
            self.changed?()
        }
        desktopPlanExpiry[id]=expiry
        DispatchQueue.main.asyncAfter(deadline:.now()+300,execute:expiry)
        if mode == .local {problems[id]=nil}
        else if problems[id] != .missingKey && problems[id] != .missingCLI {return}
        readings[id]=reading
        check(id,reading)
        changed?()
    }
    func credentialsChanged(_ id:ProviderID,removed:Bool) {
        clearSpend(id)
        guard !removed || modes[id] == .plan else {return}
        clearDesktopPlan(id)
        generations[id,default:0]+=1
        verified.remove(id)
        busy.remove(id)
        readings[id]=nil
        planHistory[id]=nil
        rebuild(id)
        set(id,.plan)
    }
    func set(_ id:ProviderID,_ mode:ProviderMode?) {
        if let mode,!id.modes.contains(mode) {return}
        if mode==nil {hidden.insert(id)} else {hidden.remove(id)}
        if persist {defaults.set(hidden.map(\.rawValue),forKey:"orbit.hidden")}
        let wasAuto=automatic.remove(id) != nil
        let previous=modes[id]
        if previous != mode || wasAuto {
            clearDesktopPlan(id)
            if id == .deepseek && previous != mode && (metering || starting) {toggleMeter()}
            readings[id]=nil;problems[id]=nil;last[id]=nil
            verified.remove(id)
            modes[id]=mode
            generations[id,default:0]+=1;busy.remove(id)
            if mode==nil {forget(id)}
            sourcesChanged?()
            if persist {
                let explicit=modes.filter{!automatic.contains($0.key)}
                defaults.set(Dictionary(uniqueKeysWithValues:explicit.map{($0.key.rawValue,$0.value.rawValue)}),forKey:"orbit.sources")
                if id == .deepseek && previous==nil && mode != nil {restoreLedger()}
            }
        }
        if mode != nil {refresh(id,force:true)}
        changed?()
    }
    func refreshVisible(dashboard:Bool=false) {
        let front=active
        for id in enabled where dashboard || id == pinned || id == front {refresh(id)}
    }
    func refresh(_ id:ProviderID,force:Bool=false) {
        guard persist,let mode=modes[id],!busy.contains(id),
              force || -(last[id] ?? .distantPast).timeIntervalSinceNow>=55 else {return}
        let generation=generations[id,default:0]
        last[id]=Date()
        busy.insert(id)
        changed?()
        refreshLocal(id)
        if mode == .local {return}
        let queue=mode == .web ? web:DispatchQueue.global(qos:.utility)
        queue.async {
            let result=Result { () throws -> (ProviderReading,String?) in
                if mode == .web {return (try PlanPage.read(id),nil)}
                let key=id.supportsKey ? try ProviderKeys.read(id,interactive:force):nil
                return (try PlanAccount.load(id,key),key?.scope)
            }
            DispatchQueue.main.async {
                guard self.generations[id,default:0]==generation else {return}
                self.busy.remove(id)
                switch result {
                case .success(let response):
                    var reading=response.0
                    self.clearDesktopPlan(id)
                    if let scope=response.1 {self.recordSpend(id,reading,scope:scope)}
                    self.problems[id]=nil
                    self.verified.insert(id)
                    if let prior=self.readings[id],reading.windows.contains(where:{next in
                        prior.windows.contains{$0.minutes==next.minutes && $0.unit==next.unit && $0.reset==next.reset && $0.usedPercent<next.usedPercent}
                    }) {self.observed(id,reading.date)}
                    if [.glm,.doubao].contains(id),mode == .plan {
                        self.planHistory[id,default:[:]].merge(ProviderEvent.buckets(reading.events)){_,new in new}
                        self.rebuild(id)
                        self.observed(id,reading.events.lazy.filter(\.usable).map(\.date).max())
                    }
                    reading.events=[]
                    self.readings[id]=reading
                    self.check(id,reading)
                case .failure(let error):
                    self.problems[id]=(error as? ProviderFailure) ?? .unavailable
                    if self.problems[id] != .network {self.verified.remove(id)}
                    if self.problems[id] != .network || -(self.readings[id]?.date ?? .distantPast).timeIntervalSinceNow>=900 {
                        self.readings[id]=nil
                    }
                    if self.problems[id] == .missingKey || self.problems[id] == .missingCLI {
                        self.readings[id]=self.desktopPlans[id]
                    }
                }
                self.changed?()
            }
        }
    }
    // One file read at a time per provider. A terminal event bypasses the
    // quota cooldown and never causes an interactive keychain request.
    func refreshLocal(_ id:ProviderID,afterTask:Bool=false) {
        guard persist,modes[id] != nil,id.modes.contains(.local) else {return}
        guard scanning.insert(id).inserted else {
            if afterTask {dirty.insert(id)}
            return
        }
        local.async {
            let (buckets,secondary,date)=autoreleasepool {
                let rows=LocalUsage.read(id)
                let marker=id == .deepseek ? "external":id == .kimi ? "kimi-work":nil
                let other=marker.map{tag in ProviderEvent.buckets(rows.filter{$0.model==tag})} ?? [:]
                let main=other.isEmpty ? rows:rows.filter{$0.model != marker}
                return (ProviderEvent.buckets(main),other,rows.lazy.filter(\.usable).map(\.date).max())
            }
            let turns=id == .deepseek ? LocalUsage.deepSeekHistory():[]
            DispatchQueue.main.async {
                self.scanning.remove(id)
                let again=self.dirty.remove(id) != nil
                guard let mode=self.modes[id] else {return}
                if self.localHistory[id] != buckets || (id == .deepseek && self.external != secondary) ||
                   (id == .kimi && self.workLog != secondary) {
                    if id == .deepseek {self.external=secondary}
                    if id == .kimi {self.workLog=secondary}
                    self.localHistory[id]=buckets
                    self.rebuild(id)
                }
                self.observed(id,date)
                if !turns.isEmpty {self.harnessHistory?(turns)}
                if mode == .local {
                    self.busy.remove(id)
                    self.problems[id]=self.totals[id]==nil && self.readings[id]==nil ? .unavailable:nil
                }
                self.changed?()
                if again {self.refreshLocal(id)}
            }
        }
    }
    func recordWork(_ turns:[ProviderTurn]) {
        guard modes[.kimi] != nil else {return}
        var changed=false
        for turn in turns where turn.state.ended {
            guard let count=turn.tokens,count>0 else {continue}
            let key=ProviderTask.digest(turn.id)
            let row=ProviderEvent(id:key,date:turn.at,total:count)
            if row.usable && count>(work[key]?.total ?? 0) {work[key]=row;changed=true}
        }
        if changed {rebuild(.kimi);self.changed?()}
    }
    // Selection controls quota queries. The chart always uses all known
    // counters. Hourly/daily summaries cover an interval, not extra requests.
    private func rebuild(_ id:ProviderID) {
        guard modes[id] != nil else {return}
        var rows=localHistory[id] ?? [:]
        if id == .deepseek {
            let requests=ledger.hours.merging(extraCode,uniquingKeysWith:+)
            rows=Self.combine(harness:rows,requests:requests,statement:statement,cloud:platformHistory,external:external)
        } else if id == .kimi && (!work.isEmpty || !workLog.isEmpty) {
            // Work emits both a desktop task total and a wire transcript.
            // Prefer the measured transcript on ties. Code stays additive.
            let desktop=ProviderBucket.cover(workLog,with:ProviderEvent.buckets(Array(work.values)))
            rows.merge(desktop,uniquingKeysWith:+)
        }
        if let plan=planHistory[id] {rows=ProviderBucket.cover(rows,with:plan)}
        history[id]=rows
        totals[id]=rows.isEmpty ? nil:rows.values.reduce(ProviderBucket(),+)
    }
    // A platform day already contains the client's requests. Keep hourly
    // detail for fully matched days and the complete counters otherwise.
    static func combine(harness:[Int:ProviderBucket],requests:[Int:ProviderBucket],
                        statement:[Int:ProviderBucket],cloud:[Int:ProviderBucket],
                        external:[Int:ProviderBucket])->[Int:ProviderBucket] {
        // A Harness request routed through the relay has no shared response
        // ID. For an overlapping hour retain the larger source. Disjoint
        // hours remain additive.
        var result=harness.merging(requests){ a,b in
            a.tokens>b.tokens || (a.tokens==b.tokens && a.measured>b.measured) ? a:b
        }
        if !statement.isEmpty {result=ProviderBucket.cover(result,with:statement)}
        if !cloud.isEmpty {
            let calendar=Calendar.current
            var grouped=[Int:[Int]]()
            for hour in result.keys {
                let day=Int(calendar.startOfDay(for:Date(timeIntervalSince1970:Double(hour))).timeIntervalSince1970)
                if cloud[day] != nil {grouped[day,default:[]].append(hour)}
            }
            for (day,value) in cloud {
                let keys=grouped[day] ?? []
                let sum=keys.reduce(ProviderBucket()){$0+(result[$1] ?? ProviderBucket())}
                if sum.tokens>value.tokens || (sum.tokens==value.tokens && sum.cache==value.cache && sum.output==value.output) {continue}
                for key in keys {result[key]=nil}
                result[day]=value
            }
        }
        result.merge(external,uniquingKeysWith:+)
        return result
    }
    private func check(_ id:ProviderID,_ value:ProviderReading) {
        for limit in value.quotaWindows {
            let key=id.rawValue+String(limit.minutes)
            guard limit.left<=10,let date=limit.reset else {lastAlert[key]=nil;continue}
            let mark=String(Int(date.timeIntervalSince1970/300))+(limit.left==0 ? "-empty":"-low")
            if lastAlert[key] != mark {lastAlert[key]=mark;low?(id,limit)}
        }
    }
    func flush() {io.sync {}}
    func updateCode(_ calls:[ProviderEvent]) {
        guard calls != code else {return}
        code=calls
        codeIDs=Set(calls.map(\.id))
        if modes[.deepseek] != nil {
            let newest=calls.lazy.map(\.date).max()
            observed(.deepseek,newest)
        }
        updateRequests(reconcile:true)
        if modes[.deepseek] != nil {changed?()}
    }
    private func updateRequests(reconcile:Bool) {
        if reconcile {extraCode=ProviderEvent.buckets(code.filter{ledger.rows[$0.id]==nil})}
        rebuild(.deepseek)
    }
    private func restoreLedger() {
        rebuild(.deepseek)
        guard fm.fileExists(atPath:storage.path.path) else {return}
        let revision=storageRevision
        io.async {
            do {
                let (prior,rows)=try self.storage.read()
                let snapshot=Result {try self.storage.platformHistory()}
                let report=ProviderEvent.buckets(rows)
                let latest=prior.rows.values.lazy.map(\.date).max()
                DispatchQueue.main.async {
                    guard revision==self.storageRevision,self.modes[.deepseek] != nil else {return}
                    var merged=prior
                    for event in self.ledger.rows.values {_=merged.insert(event)}
                    self.ledger=merged
                    self.observed(.deepseek,latest)
                    self.observed(.deepseek,self.code.lazy.map(\.date).max())
                    self.observed(.deepseek,rows.lazy.map(\.date).max())
                    self.statement=report
                    if case let .success(saved)=snapshot {
                        self.platformHistory=ProviderEvent.buckets(saved?.rows ?? [])
                        self.platformHistoryDate=saved?.newest
                        if let latest=saved?.rows.last?.date {self.observed(.deepseek,latest)}
                    } else {self.storageError()}
                    self.updateRequests(reconcile:true)
                    self.changed?()
                }
            } catch {self.storageError()}
        }
    }
    func record(_ events:[ProviderEvent]) {
        guard modes[.deepseek] == .plan else {return}
        let added=events.filter{ledger.insert($0)}
        if !added.isEmpty {
            observed(.deepseek,added.lazy.map(\.date).max())
            updateRequests(reconcile:added.contains{codeIDs.contains($0.id)})
            if persist {
                io.async {
                    do {try self.storage.save(added)} catch {self.storageError()}
                }
            }
            refresh(.deepseek)
        }
        changed?()
    }
    func clearLedger() {
        clearSpend(.deepseek)
        storageRevision+=1
        platformHistory=[:]
        platformHistoryDate=nil
        ledger=DeepLedger()
        activity[.deepseek]=code.lazy.map(\.date).max()
        statement=[:]
        updateRequests(reconcile:true)
        message=nil
        changed?()
        if persist {io.async {do {try self.storage.save([],clear:true)} catch {self.storageError()}}}
    }
    private func storageError() {
        DispatchQueue.main.async {self.message=tr("无法读写本机用量","Cannot access local usage");self.changed?()}
    }
    func load(_ file:URL) {
        let generation=generations[.deepseek,default:0],revision=storageRevision
        let bill=["zip","csv"].contains(file.pathExtension.lowercased())
        message=tr("正在核对用量…","Checking usage…")
        io.async {
            let rows:[ProviderEvent]
            if bill {rows=DeepStatement.parse(file)}
            else {
                let data=(try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize).flatMap{$0<=32*1024*1024 ? try? Data(contentsOf:file):nil}
                rows=data.map(DeepLedger.parseFile) ?? []
            }
            let report=bill ? ProviderEvent.buckets(rows):[:]
            DispatchQueue.main.async {
                guard self.generations[.deepseek,default:0]==generation,self.storageRevision==revision else {return}
                if rows.isEmpty || (bill && report.isEmpty) {
                    self.message=tr("未识别用量，请检查文件类型和计数列","No usage found. Check the file format and columns.")
                } else if bill {
                    self.statement=report
                    self.observed(.deepseek,rows.lazy.map(\.date).max())
                    self.rebuild(.deepseek)
                    self.io.async {
                        do {try self.storage.save(rows,statement:true)} catch {self.storageError()}
                    }
                    self.message=tr("已载入账单，点用量趋势查看历史","Statement loaded. Open Token trend for history.")
                } else {
                    let before=self.ledger.rows.count
                    self.record(rows)
                    let n=self.ledger.rows.count-before
                    self.message=tr("新增 \(n) 条用量记录","Added \(n) usage records")
                }
                self.changed?()
            }
        }
    }
    func toggleMeter() {
        guard persist,modes[.deepseek] == .plan else {return}
        relayRevision+=1
        let revision=relayRevision
        if starting || metering {
            starting=false;metering=false;meter.stop()
            for item in deepTasks.reset() {apiTask?(item)}
            defaults.set(false,forKey:"orbit.relay")
        } else {
            starting=true
            meter.start(requestAlerts:defaults.bool(forKey:"orbit.relayRequestAlerts"),onTask:{[weak self] report in
                guard let self,self.relayRevision==revision,self.metering else {return}
                if let item=self.deepTasks.record(report) {self.apiTask?(item)}
            },onUsage:{[weak self] event in
                guard let self, self.relayRevision==revision else {return}
                if event.usable,self.ledger.rows[event.id]==nil,!self.codeIDs.contains(event.id) {
                    self.liveOutput?(event)
                }
                self.record([event])
            },onState:{[weak self] ready in
                guard let self,self.relayRevision==revision,self.starting || self.metering else {return}
                if !ready && (self.starting || self.metering) {self.message=tr("监听失败，请检查本机端口","Local port unavailable")}
                if !ready {for item in self.deepTasks.reset() {self.apiTask?(item)}}
                self.metering=ready;self.starting=false
                defaults.set(ready,forKey:"orbit.relay")
                self.changed?()
            })
        }
        changed?()
    }
}

#if VERIFY
extension ProviderHub {
    func previewLocal(_ id:ProviderID,_ rows:[ProviderEvent]) {
        localHistory[id]=ProviderEvent.buckets(rows)
        rebuild(id)
        changed?()
    }
    func previewStatement(_ rows:[ProviderEvent]) {
        statement=ProviderEvent.buckets(rows)
        rebuild(.deepseek)
        changed?()
    }
    func preview(_ values:[ProviderID:ProviderReading]) {
        readings=values
        modes=values.mapValues{$0.plan=="Web" ? .web:.plan}
        history=[:];totals=[:];planHistory=[:];automatic=[];work=[:];workLog=[:]
        localHistory=values.filter{$0.key != .deepseek}.mapValues{ProviderEvent.buckets($0.events)}
        if let events=values[.kimi]?.events {
            workLog=ProviderEvent.buckets(events.filter{$0.model=="kimi-work"})
            localHistory[.kimi]=ProviderEvent.buckets(events.filter{$0.model != "kimi-work"})
        }
        ledger=DeepLedger()
        statement=[:]
        for event in values[.deepseek]?.events ?? [] {_=ledger.insert(event)}
        for id in enabled {rebuild(id)}
        chartFilter=nil
        pinned=nil
        hidden=[];verified=[];activity=[:];taskSources=[]
        changed?()
    }
}
#endif
