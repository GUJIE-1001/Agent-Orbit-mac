import AppKit
import CryptoKit
import Darwin

enum Agent: String, CaseIterable {
    case openAI = "ChatGPT", gemini = "Gemini", antigravity = "Antigravity", claude = "Claude"
    var bundle: String {
        switch self {
        case .openAI: return "com.openai.codex"
        case .gemini: return "com.google.GeminiMacOS"
        case .antigravity: return "com.google.antigravity"
        case .claude: return "com.anthropic.claudefordesktop"
        }
    }
    var appNames: [String] {
        switch self {
        case .openAI: return ["Codex", "ChatGPT"]
        case .gemini: return ["Gemini"]
        case .antigravity: return ["Antigravity", "Antigravity IDE", "Google Antigravity"]
        case .claude: return ["Claude", "Claude Code"]
        }
    }
    func matches(bundleIdentifier id: String?, name: String? = nil) -> Bool {
        if let id {
            let low = id.lowercased()
            if low == bundle.lowercased() { return true }
            if self == .openAI && low == "com.openai.chat" { return true }
            if self == .antigravity {
                if low == "com.google.antigravity" || low.hasPrefix("com.google.antigravity.") || low == "com.google.antigravity-ide" { return true }
            }
        }
        if self == .antigravity, let name {
            let low = name.lowercased()
            if low == "antigravity" || low == "antigravity ide" || low == "google antigravity" { return true }
        }
        return false
    }
    static func find(_ id: String?, name: String? = nil) -> Agent? {
        if let exact = allCases.first(where: { $0.matches(bundleIdentifier: id) }) { return exact }
        if let name { return allCases.first(where: { $0.matches(bundleIdentifier: nil, name: name) }) }
        return nil
    }
    static func find(_ app: NSRunningApplication?) -> Agent? {
        guard let app else { return nil }
        return find(app.bundleIdentifier, name: app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent)
    }
    func runningApps() -> [NSRunningApplication] {
        let direct = NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
        if !direct.isEmpty && self != .openAI && self != .antigravity { return direct }
        let matched = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && matches(bundleIdentifier: $0.bundleIdentifier,
                                        name: $0.localizedName ?? $0.bundleURL?.deletingPathExtension().lastPathComponent)
        }
        return matched.isEmpty ? direct : matched
    }
    func openApp() {
        if let running = runningApps().first(where: { !$0.isTerminated && $0.activationPolicy == .regular }) {
            running.unhide()
            if running.activate(options: []) { return }
        }
        var url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
        if url == nil && self == .openAI {
            url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.chat")
        }
        if url == nil && self == .antigravity {
            for alt in ["com.google.Antigravity", "com.google.antigravity-ide", "com.google.antigravity.ide"] {
                if let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: alt) { url = found; break }
            }
        }
        if url == nil && self == .antigravity {
            for root in [URL(fileURLWithPath: "/Applications"), fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")] {
                for appName in ["Antigravity.app", "Antigravity IDE.app"] {
                    let candidate = root.appendingPathComponent(appName)
                    if fm.fileExists(atPath: candidate.path) { url = candidate; break }
                }
                if url != nil { break }
            }
        }
        guard let url else {
            if self == .antigravity { Agent.gemini.openApp() }
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }
}

typealias JSON = [String: Any]
let home = FileManager.default.homeDirectoryForCurrentUser.path
let fm = FileManager.default
let defaults = UserDefaults.standard
enum Language {
    static var english = defaults.string(forKey:"language") == "en"
}
func tr(_ zh:String,_ en:String)->String {Language.english ? en:zh}

enum OrbitTheme:String,CaseIterable {
    case glass,light,dark,warm
    static var current:OrbitTheme = {
        #if VERIFY
        return .glass
        #else
        let raw=defaults.string(forKey:"orbit.theme") ?? ""
        if raw == "obsidian" {return .dark}
        return OrbitTheme(rawValue:raw) ?? .glass
        #endif
    }()
    static func save(_ theme:OrbitTheme) {
        current=theme
        #if !VERIFY
        defaults.set(theme.rawValue,forKey:"orbit.theme")
        #endif
    }
    var isLight:Bool {self == .light || self == .warm}
    var isTranslucent:Bool {self == .glass}
    var title:String {
        switch self {
        case .glass:return tr("液态玻璃","Glass")
        case .light:return tr("浅色","Light")
        case .dark:return tr("深色","Dark")
        case .warm:return tr("暖色","Warm")
        }
    }
    var symbol:String {
        switch self {
        case .glass:return "drop.halffull"
        case .light:return "sun.max.fill"
        case .dark:return "moon.fill"
        case .warm:return "leaf.fill"
        }
    }
}

func dict(_ data: Data) -> JSON? { (try? JSONSerialization.jsonObject(with: data)) as? JSON }
func unix(_ x: Any?) -> Date? {
    if let n = x as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue > 0, n.doubleValue.isFinite {
        return Date(timeIntervalSince1970: n.doubleValue / (n.doubleValue > 1e11 ? 1000 : 1))
    }
    guard let s = x as? String else { return nil }
    let style=Date.ISO8601FormatStyle(includingFractionalSeconds:s.contains("."))
    return try? style.parse(s)
}
func shortRemaining(_ d: Date) -> String {
    let mins = Int(ceil(d.timeIntervalSinceNow / 60))
    if mins <= 0 {return tr("待更新","Pending")}
    if mins >= 1440 {return "\(mins/1440)d \(mins/60%24)h"}
    if mins >= 60 {return "\(mins/60)h \(mins%60)m"}
    return "\(mins)m"
}
func elapsed(_ t: TimeInterval) -> String {
    let s = max(0,Int(t))
    return s >= 3600 ? String(format:"%d:%02d:%02d",s/3600,s/60%60,s%60)
                     : String(format:"%02d:%02d",s/60,s%60)
}
func hm(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.hour,.minute], from:d)
    return String(format:"%02d:%02d",c.hour ?? 0,c.minute ?? 0)
}
// Only a confirmed Gemini Apps tier can select a weekly reference amount.
enum GeminiBasis:String,CaseIterable,Codable {
    case pro="Pro",ultra5="Ultra 5×",ultra20="Ultra 20×"
    var weekly:Int {
        switch self {
        case .pro:return 258_000_000
        case .ultra5:return 1_291_000_000
        case .ultra20:return 5_164_000_000
        }
    }
    func tokens(_ percent:Int)->Int {weekly/100*percent}

    static func plan(_ name:String?)->String? {
        guard let name,name.utf8.count<96 else {return nil}
        var key=name.lowercased().replacingOccurrences(of:"×",with:"x")
        key.removeAll{$0.isWhitespace || "_-()".contains($0)}
        if key.hasPrefix("googleai") {key.removeFirst(8)}
        switch key {
        case "pro":return pro.rawValue
        case "ultra5x","ultrax5":return ultra5.rawValue
        case "ultra20x","ultrax20":return ultra20.rawValue
        case "ultra":return "Ultra"
        case "free":return "Free"
        case "plus":return "Plus"
        default:return nil
        }
    }
    static func confirmed(_ name:String?)->Self? {plan(name).flatMap(Self.init(rawValue:))}
}

struct WindowLimit: Equatable {
    let left: Int
    let reset: Date
    let minutes: Int
    var fresh: Bool { reset > Date() }
    var label: String {
        if minutes == 10080 { return tr("每周","Weekly") }
        if minutes == 1440 { return tr("每日","Daily") }
        return minutes % 60 == 0 ? tr("\(minutes/60) 小时","\(minutes/60) hours") : tr("\(minutes) 分钟","\(minutes) min")
    }
    init(left:Int, reset:Date, minutes:Int) {self.left=left; self.reset=reset; self.minutes=minutes}
    init?(_ raw: Any?, minutes defaultMins: Int) {
        guard let x = raw as? JSON,
              let used = (x["usedPercent"] ?? x["used_percent"] ?? x["utilization"]) as? NSNumber,
              CFGetTypeID(used) != CFBooleanGetTypeID(),(0...100).contains(used.doubleValue),
              let date = unix(x["resetsAt"] ?? x["resets_at"]) else {return nil}
        let duration=x["windowDurationMins"] ?? x["window_minutes"]
        var mins=defaultMins
        if let duration {
            guard let n=duration as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),
                  let value=n as? Int,(1...525600).contains(value) else {return nil}
            mins=value
        }
        let left=100-used.doubleValue
        self.init(left:left>0 ? max(1,Int(left.rounded())):0,reset:date,minutes:mins)
    }
}
struct Quota: Equatable {
    var primary: WindowLimit?
    var week: WindowLimit?
    var date: Date
    var plan: String?
    var live = false
    // Session-scoped, never included in the on-disk meter or token index.
    var googleTag:String?
    // Keep exact individual tiers separate from the compact badges and
    // historical weekly allowances. Never retain a raw subscription label.
    enum PersonalTier:Equatable {
        case go,plus,pro100,pro200,pro500
        case claudePro,claudeMax,claudeMax5,claudeMax20,claudeUltra
        case unavailable
    }
    var personalTier:PersonalTier?
    var valid: Bool { first != nil || second != nil }
    var first: WindowLimit? {primary?.fresh == true ? primary : nil}
    var second: WindowLimit? {week?.fresh == true ? week : nil}
    func limits(_ agent:Agent)->[WindowLimit] {
        let visible=[first,second].compactMap{$0}
        return agent == .openAI && plan=="Pro" ? visible.filter{$0.minutes != 300}:visible
    }
    static func claudeBadge(_ label:String)->String? {
        var name=label.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if name.hasSuffix(" plan") {name.removeLast(5)}
        if ["免费","免費","免费版","免費版"].contains(name) {return "Free"}
        if name.hasPrefix("claude ") {name.removeFirst(7)}
        guard ["free","pro","max","max 5x","max 20x","max 5×","max 20×","team","enterprise","ultra"].contains(name) else {return nil}
        return name.hasPrefix("max") ? "Max":name.capitalized
    }
    static func subscription(_ raw:JSON,claude:Bool=false)->String? {
        let keys=claude ? ["planType","plan_type","subscription_type","plan","rate_limit_tier"]:["planType","plan_type"]
        for k in keys {
            guard let s=raw[k] as? String,s.utf8.count<64 else {continue}
            var key=s.lowercased().replacingOccurrences(of:"×",with:"x").filter{$0.isLetter || $0.isNumber}
            for prefix in ["chatgpt","defaultclaude","claude"] where key.hasPrefix(prefix) {key.removeFirst(prefix.count)}
            switch key {
            case "pro","prolite","pro5x","pro20x","pro100","pro200":return "Pro"
            case "promax","pro500":if !claude {return "Pro"}
            case "max","max5x","max20x":return "Max"
            case "free","plus","team","business","enterprise","edu","go","ultra":return key.capitalized
            default:continue
            }
        }
        return nil
    }
    // Accept only structured tier identifiers. A collapsed "Pro" badge
    // cannot identify the Codex plan type that produced it.
    // https://github.com/openai/codex/blob/main/codex-rs/tui/src/subscription.rs
    static func personalTier(_ rows:[JSON],claude:Bool=false)->PersonalTier? {
        let keys=claude ? ["planType","plan_type","subscription_type","plan","rate_limit_tier"]:["planType","plan_type"]
        var result:PersonalTier?
        for row in rows {
            for key in ["billing_period","billingPeriod","billing_interval","billingInterval","billing_cycle","billingCycle"] {
                guard let value=row[key],!(value is NSNull) else {continue}
                guard let period=value as? String,["month","monthly"].contains(period.lowercased()) else {return .unavailable}
            }
            for key in keys {
                guard let value=row[key],!(value is NSNull) else {continue}
                guard let raw=value as? String,raw.utf8.count<64 else {return .unavailable}
                var name=raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
                    .replacingOccurrences(of:"×",with:"x").replacingOccurrences(of:"_",with:" ")
                    .replacingOccurrences(of:"-",with:" ")
                let prefixes=claude ? ["default claude ","claude "]:["chatgpt "]
                if let prefix=prefixes.first(where:{name.hasPrefix($0)}) {name.removeFirst(prefix.count)}
                let tier:PersonalTier
                switch (claude,name) {
                case (false,"go"):tier = .go
                case (false,"plus"):tier = .plus
                case (false,"prolite"),(false,"pro100"),(false,"pro5x"),
                     (false,"pro lite"),(false,"pro 100"),(false,"pro 5x"):tier = .pro100
                case (false,"pro200"),(false,"pro20x"),(false,"pro 200"),(false,"pro 20x"):tier = .pro200
                case (false,"pro") where raw=="pro":tier = .pro200
                case (false,"promax"),(false,"pro500"),(false,"pro max"),(false,"pro 500"):tier = .pro500
                case (true,"pro"):tier = .claudePro
                case (true,"max"):tier = .claudeMax
                case (true,"max5x"),(true,"max 5x"):tier = .claudeMax5
                case (true,"max20x"),(true,"max 20x"):tier = .claudeMax20
                case (true,"ultra"):tier = .claudeUltra
                default:return .unavailable
                }
                // Claude can put a generic subscription_type and a more
                // precise rate_limit_tier on the same usage sample.
                if let prior=result,prior != tier {
                    if tier == .claudeMax && (prior == .claudeMax5 || prior == .claudeMax20) {continue}
                    guard prior == .claudeMax && (tier == .claudeMax5 || tier == .claudeMax20) else {return .unavailable}
                }
                result=tier
            }
        }
        return result
    }
    static func parse(_ raw: JSON, date:Date, live: Bool = false, claude: Bool = false, allowUnscopedCodex: Bool = false) -> Quota? {
        if !claude {
            let id=(raw["limitId"] ?? raw["limit_id"]) as? String
            if let id {
                guard id.lowercased()=="codex" else {return nil}
            } else if !allowUnscopedCodex {return nil}
        }
        var p = WindowLimit(raw[claude ? "five_hour":"primary"], minutes:300)
        var w = WindowLimit(raw[claude ? "seven_day":"secondary"], minutes:10080)
        // Some Codex plans expose just one seven-day limit as "primary".
        if !claude,p?.minutes==10080 {
            if w?.minutes==10080 {p=nil} else {swap(&p,&w)}
        }
        guard p != nil || w != nil else {return nil}
        return Quota(primary:p,week:w,date:date,plan:subscription(raw,claude:claude),live:live,
                     personalTier:personalTier([raw],claude:claude))
    }
}
// Kept only for a live, single-question Codex request. Never persisted.
struct CodexQuestion:Equatable {
    let title:String
    let options:[String]
}

struct Job: Equatable {
    let id: String
    let agent: Agent
    let title: String
    let start: Date
    var isCodex = false
    var uncertain = false
    var threadID:UUID?
    var questionID:String?
    var otherQuestionIDs=[String]()
    var codexQuestion:CodexQuestion?
    var isGravity:Bool {agent == .antigravity || id.hasPrefix("ag:")}
    var isClaudeCode:Bool {agent == .claude && id.hasPrefix("cc:")}
    var isGeminiCLI:Bool {agent == .gemini && id.hasPrefix("gcli:")}
    var app: String {isClaudeCode ? "Claude Code" : isGravity ? "Antigravity" : isGeminiCLI ? "Gemini CLI" : isCodex ? "Codex" : agent.rawValue}
    var displayTitle:String {
        if !title.isEmpty && !defaults.bool(forKey:"private") {return title}
        let kind = isCodex || isGravity || isClaudeCode || isGeminiCLI ? tr("任务","task"):tr("回复","reply")
        return app+" "+kind+"  ·  "+hm(start)
    }
}
enum End {
    case done, stop, fail, unknown
    var label:String {
        switch self {
        case .done:return tr("已完成","Completed")
        case .stop:return tr("已停止","Stopped")
        case .fail:return tr("失败","Failed")
        case .unknown:return tr("已结束","Ended")
        }
    }
}
struct ResultEvent: Equatable {
    var job: Job
    var end: End
    var at: Date
}
// Keep the full fractional weekly utilization. The display rounds to a
// whole percent, which would hide many short Claude replies.
struct ClaudeReading:Equatable,Codable {
    let at:Date,reset:Date
    let used:Int // millionths of a full week
    let plan:String?
    let scope:Data?
    init?(_ sample:JSON,scope:Data?=nil) {
        guard let date=unix(sample["t"]),date.timeIntervalSinceNow<=60,
              let usage=sample["u"] as? JSON,let limit=usage["seven_day"] as? JSON,
              let pct=limit["utilization"] as? NSNumber,CFGetTypeID(pct) != CFBooleanGetTypeID(),
              (0...100).contains(pct.doubleValue),
              let end=unix(limit["resets_at"] ?? limit["resetsAt"]),end>date,
              end.timeIntervalSince(date)<=170*3600 else {return nil}
        self.scope=scope ?? (sample["org"] as? String).map{Data(SHA256.hash(data:Data($0.utf8)).prefix(16))}
        at=date;reset=end;used=Int((pct.doubleValue*10000).rounded())
        plan=Quota.subscription(usage,claude:true) ?? Quota.subscription(sample,claude:true)
    }
}
struct Snapshot: Equatable {
    var codex: Quota?
    var claude: Quota?
    var gemini: Quota?
    var antigravity: Quota?
    var claudeSample: Date?
    var claudeReadings=[ClaudeReading]()
    var geminiCount: Int?
    var geminiSample: Date?
    var jobs: [Job] = []
    var sqlAvailable = false
    var geminiAvailable = false
    var cgLog = false
    func quota(_ a: Agent) -> Quota? {
        switch a {
        case .openAI: return codex
        case .claude: return claude
        case .gemini: return gemini
        case .antigravity: return antigravity
        }
    }
    func timestamp(_ a:Agent)->Date? {
        quota(a)?.date ?? (a == .gemini ? geminiSample : a == .claude ? claudeSample : nil)
    }
    func overview(_ a:Agent)->String {
        let q=quota(a)
        let values=(q?.limits(a) ?? []).map{$0.label+" \($0.left)%"}
        if !values.isEmpty {return values.joined(separator:" · ")}
        if a == .gemini, let n=geminiCount, n>0, let d=geminiSample, -d.timeIntervalSinceNow<86400 {
            return tr("已达限额","Limit reached")
        }
        return tr("暂无额度数据","Quota unavailable")
    }
}

struct MemorySample {
    let used: Double, total: Double, wired: Double, compressed: Double
    let pressure: Int32
    var value: String { String(format:"%.1f / %.0f GB",used,total) }
    var details:String {String(format:tr("联动 %.1f · 压缩 %.1f GB","Wired %.1f · Comp %.1f GB"),wired,compressed)}
    var state: String {
        switch pressure { case 1:return tr("正常","Normal"); case 2:return tr("偏高","Elevated"); case 4:return tr("高","High"); default:return "" }
    }
    // Activity Monitor uses physical compressed pages, not the uncompressed page count.
    // Subtract purgeable memory, and exclude the file cache from anonymous memory.
    static func read() -> MemorySample? {
        var vm = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:vm)/MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer {mach_port_deallocate(mach_task_self_,host)}
        let status = withUnsafeMutablePointer(to:&vm) {
            $0.withMemoryRebound(to:integer_t.self,capacity:Int(count)) { ptr in
                host_statistics64(host,HOST_VM_INFO64,ptr,&count)
            }
        }
        guard status == KERN_SUCCESS else {return nil}
        let gib = 1073741824.0, page = Double(vm_kernel_page_size)/gib
        let total = Double(ProcessInfo.processInfo.physicalMemory)/gib
        let anon = max(0,Double(vm.internal_page_count)-Double(vm.purgeable_count))*page
        let wire = Double(vm.wire_count)*page, comp=Double(vm.compressor_page_count)*page
        var level:Int32 = 0, len = MemoryLayout<Int32>.size
        _ = sysctlbyname("kern.memorystatus_vm_pressure_level",&level,&len,nil,0)
        return MemorySample(used:min(total,anon+wire+comp),total:total,wired:wire,compressed:comp,pressure:level)
    }
}

// Sum measured input tokens before dividing. Requests without cache counters
// never count as misses, and response tokens are not part of this denominator.
struct CacheSample: Codable, Equatable {
    var hit=0, miss=0
    var rate:Double? { hit+miss == 0 ? nil : Double(hit)*100/Double(hit+miss) }
    var percent:String { rate.map{String(format:"%.1f%%",$0)} ?? "—" }
    static func + (a:Self,b:Self)->Self { Self(hit:a.hit+b.hit,miss:a.miss+b.miss) }
    static func measured(_ hit:Int?,_ input:Int?) -> Self? {
        guard let hit,let input,(1...1_000_000_000_000).contains(input),(0...input).contains(hit) else {return nil}
        return Self(hit:hit,miss:input-hit)
    }
}

// Published context window capacities for recognized model families when a
// client records exact single-call prompt tokens + model ID without repeating
// context_window on every line. Unknown models return nil — never guess.
enum ModelContextWindow {
    private static let lock=NSLock()
    private static var dynamicLimits=[String:Int]()

    static func recordLimit(for model:String,_ raw:Any?) {
        guard let n=raw as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),
              let limit=n as? Int,(4096...10_000_000).contains(limit) else {return}
        let key=model.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else {return}
        lock.lock()
        dynamicLimits[key]=limit
        lock.unlock()
    }

    static func recordedLimit(for model:String?)->Int? {
        guard let key=model?.trimmingCharacters(in:.whitespacesAndNewlines).lowercased(),!key.isEmpty else {return nil}
        lock.lock(); defer {lock.unlock()}
        return dynamicLimits[key]
    }

    static func limit(for model:String?,explicit:Int?=nil,dynamic:Int?=nil,used:Int?=nil)->Int? {
        if let explicit,(4096...10_000_000).contains(explicit) {return explicit}
        if let dynamic,(4096...10_000_000).contains(dynamic) {return dynamic}
        if let cached=recordedLimit(for:model),(4096...10_000_000).contains(cached) {return cached}
        guard var key=model?.trimmingCharacters(in:.whitespacesAndNewlines).lowercased(),!key.isEmpty else {return nil}
        if let slash=key.lastIndex(of:"/") {key=String(key[key.index(after:slash)...])}
        if let dot=key.range(of:"anthropic.") {key=String(key[dot.upperBound...])}
        if let colon=key.firstIndex(of:":"),!key.contains("[1m]") {
            let prefix=String(key[..<colon])
            if !prefix.isEmpty {key=prefix}
        }
        // Gemini 1.5 / 2.0 / 2.5 / 3 / 4
        if key.hasPrefix("gemini-4") || key.hasPrefix("gemini-3") ||
           key.hasPrefix("gemini-2.5") || key.hasPrefix("gemini-2.0") || key.hasPrefix("gemini-2-") {
            return 1_048_576
        }
        if key.hasPrefix("gemini-1.5-pro") {return 2_097_152}
        if key.hasPrefix("gemini-1.5") {return 1_048_576}
        // Claude 3.5 / 3.7 / 4.x
        if key.hasPrefix("claude-") {
            if key.contains("[1m]") || key.contains("-1m") || key.hasSuffix("1m") {return 1_000_000}
            let isClaude4=key.hasPrefix("claude-4") || key.hasPrefix("claude-opus-4") ||
                key.hasPrefix("claude-sonnet-4") || key.hasPrefix("claude-haiku-4")
            if isClaude4 {
                if let used,used>200_000,used<=1_000_000 {return 1_000_000}
                return 200_000
            }
            if key.hasPrefix("claude-3-7") || key.hasPrefix("claude-3.7") ||
               key.hasPrefix("claude-3-5") || key.hasPrefix("claude-3.5") ||
               key.hasPrefix("claude-3-opus") || key.hasPrefix("claude-3-sonnet") ||
               key.hasPrefix("claude-3-haiku") {
                return 200_000
            }
            return nil
        }
        // OpenAI GPT / o-series
        if key.hasPrefix("gpt-5") || key.hasPrefix("codex-") {return 400_000}
        if key.hasPrefix("gpt-4.1") {return 1_047_576}
        if key.hasPrefix("gpt-4o") || key.hasPrefix("gpt-4-turbo") {return 128_000}
        if key=="o1" || key.hasPrefix("o1-") || key=="o3" || key.hasPrefix("o3-") || key=="o4" || key.hasPrefix("o4-") {
            return 200_000
        }
        // DeepSeek
        if key.hasPrefix("deepseek-v3") || key.hasPrefix("deepseek-r1") ||
           key.hasPrefix("deepseek-chat") || key.hasPrefix("deepseek-reasoner") {
            return 128_000
        }
        // Qwen
        if key.hasPrefix("qwen3") || key.hasPrefix("qwen-3") {
            if key.contains("1m") {return 1_000_000}
            if let used,used>131_072,used<=262_144 {return 262_144}
            return 131_072
        }
        if key.hasPrefix("qwen2.5") || key.hasPrefix("qwen-2.5") || key.hasPrefix("qwq-") {return 131_072}
        // Kimi / Moonshot
        if key.hasPrefix("kimi-k2-0711") {return 131_072}
        if key.hasPrefix("kimi-k2") {return 262_144}
        if key.hasPrefix("moonshot-v1-128k") {return 131_072}
        if key.hasPrefix("moonshot-v1-32k") {return 32_768}
        if key.hasPrefix("moonshot-v1-8k") {return 8_192}
        // Zhipu GLM
        if key.hasPrefix("glm-4-long") {return 1_000_000}
        if key.hasPrefix("glm-5") || key.hasPrefix("glm-4.7") || key.hasPrefix("glm-4.6") {return 200_000}
        if key.hasPrefix("glm-4.5") || key.hasPrefix("glm-4-plus") || key.hasPrefix("glm-4-air") || key.hasPrefix("glm-4-flash") {
            return 131_072
        }
        // MiniMax
        if key.hasPrefix("minimax-m2") {return 204_800}
        if key.hasPrefix("minimax-m1") || key.hasPrefix("minimax-text-01") {return 1_000_000}
        // Grok
        if key.hasPrefix("grok-4") || key.hasPrefix("grok-code") {return 256_000}
        if key.hasPrefix("grok-3") {return 131_072}
        return nil
    }
}
