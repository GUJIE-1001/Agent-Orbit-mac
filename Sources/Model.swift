import AppKit
import CryptoKit
import Darwin

enum Agent: String, CaseIterable {
    case openAI = "ChatGPT", gemini = "Gemini", claude = "Claude"
    var bundle: String {
        switch self {
        case .openAI: return "com.openai.codex"
        case .gemini: return "com.google.GeminiMacOS"
        case .claude: return "com.anthropic.claudefordesktop"
        }
    }
    static func find(_ id: String?) -> Agent? { allCases.first { $0.bundle == id } }
    func openApp() {
        guard let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle) else {return}
        let config=NSWorkspace.OpenConfiguration()
        config.activates=true
        NSWorkspace.shared.openApplication(at:url, configuration:config)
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
            case "max","max5x","max20x":return "Max"
            case "free","plus","team","business","enterprise","edu","go","ultra":return key.capitalized
            default:continue
            }
        }
        return nil
    }
    static func parse(_ raw: JSON, date:Date, live: Bool = false, claude: Bool = false) -> Quota? {
        if !claude && ((raw["limitId"] ?? raw["limit_id"]) as? String)?.lowercased() != "codex" {return nil}
        var p = WindowLimit(raw[claude ? "five_hour":"primary"], minutes:300)
        var w = WindowLimit(raw[claude ? "seven_day":"secondary"], minutes:10080)
        // Some Codex plans expose just one seven-day limit as "primary".
        if !claude,p?.minutes==10080 {
            if w?.minutes==10080 {p=nil} else {swap(&p,&w)}
        }
        guard p != nil || w != nil else {return nil}
        return Quota(primary:p,week:w,date:date,plan:subscription(raw,claude:claude),live:live)
    }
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
    var isGravity:Bool {agent == .gemini && id.hasPrefix("ag:")}
    var isClaudeCode:Bool {agent == .claude && id.hasPrefix("cc:")}
    var app: String {isClaudeCode ? "Claude Code" : isGravity ? "Antigravity" : isCodex ? "Codex" : agent.rawValue}
    var displayTitle:String {
        if !title.isEmpty && !defaults.bool(forKey:"private") {return title}
        let kind = isCodex || isGravity || isClaudeCode ? tr("任务","task"):tr("回复","reply")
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
    var claudeSample: Date?
    var claudeReadings=[ClaudeReading]()
    var geminiCount: Int?
    var geminiSample: Date?
    var jobs: [Job] = []
    var sqlAvailable = false
    var geminiAvailable = false
    var cgLog = false
    func quota(_ a: Agent) -> Quota? {
        switch a {case .openAI: return codex; case .claude: return claude; case .gemini: return gemini}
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
