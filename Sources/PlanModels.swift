import Foundation
import CryptoKit

enum ProviderID: String, Codable, CaseIterable {
    case grok, deepseek, kimi, minimax, glm, qwen, doubao, tencent, baidu
    case hermes, openclaw, opencode, cursor, copilot, workbuddy
}

struct ProviderWindow: Codable, Equatable {
    let minutes: Int // 43200 month, 10080 week, 1440 day, 300 five hours, 0 other
    let usedPercent: Double
    var reset: Date? = nil
    var used: Double? = nil
    var total: Double? = nil
    var unit: String? = nil
}

struct ProviderReading: Codable, Equatable {
    var plan: String? = nil
    var windows: [ProviderWindow] = []
    var balance: Double? = nil
    var currency: String? = nil
    var date: Date = Date()
    var events: [ProviderEvent] = []
    var granted: Double? = nil
    var toppedUp: Double? = nil
    var available: Bool? = nil
    // Lifetime or package summary only. Never count this as an event for today.
    var aggregate: ProviderEvent? = nil
    // Account-level counters, never attached to a local message or token event.
    var billedToday: Double? = nil
    var billedTotal: Double? = nil

    func money(_ n:Double?)->String {
        guard let n else {return "—"}
        return (currency=="CNY" ? "¥":currency=="USD" ? "$":(currency ?? ""))+String(format:abs(n)<0.01 && n != 0 ? "%.4f":"%.2f",n)
    }
}

struct ProviderEvent: Codable, Equatable {
    let id: String // stable, unique per provider and source. No messages, API keys or personal paths.
    let date: Date
    let total: Int
    var input: Int? = nil // inclusive of cache hits
    var output: Int? = nil
    var hit: Int? = nil
    var miss: Int? = nil
    var model: String? = nil
}

enum ProviderFailure: Error {
    case missingKey, unauthorized, unavailable, missingCLI, invalidResponse, network, unsupported
}

struct ProviderBucket: Equatable {
    var tokens=0
    var input=0, output=0, requests=0, measured=0
    var cache=CacheSample()
    var dailyTokens=0
    var api=APITally()
    mutating func add(_ event: ProviderEvent) {
        if event.id.hasPrefix("statement:d:") {dailyTokens+=event.total}
        tokens+=event.total
        api.add(model:event.model,tokens:event.total)
        requests+=1
        if let n=event.input { input+=n }
        if let n=event.output { output+=n }
        if let h=event.hit,let m=event.miss,h+m>0 {
            cache=cache+CacheSample(hit:h,miss:m)
            measured+=1
        }
    }
    static func +(a:Self,b:Self)->Self {
        Self(tokens:a.tokens+b.tokens,input:a.input+b.input,output:a.output+b.output,
             requests:a.requests+b.requests,measured:a.measured+b.measured,cache:a.cache+b.cache,dailyTokens:a.dailyTokens+b.dailyTokens,
             api:a.api+b.api)
    }

    // A statement can repeat an entire day or hour of individual requests.
    // Keep details when they already cover the summary (or are newer).
    static func cover(_ details:[Int:Self],with summary:[Int:Self],calendar:Calendar = .current)->[Int:Self] {
        guard !details.isEmpty else {return summary}
        var rows=details
        let daily=summary.filter{$0.value.dailyTokens>0}
        if !daily.isEmpty {
            let grouped=Dictionary(grouping:details.keys) { time in
                Int(calendar.startOfDay(for:Date(timeIntervalSince1970:Double(time))).timeIntervalSince1970)
            }
            for (day,total) in daily {
                let keys=grouped[day] ?? []
                guard total.tokens>keys.reduce(0,{$0+(details[$1]?.tokens ?? 0)}) else {continue}
                for key in keys {rows[key]=nil}
                rows[day]=total
            }
        }
        for (hour,total) in summary where total.dailyTokens==0 {
            if let local=rows[hour],local.tokens>total.tokens ||
                (local.tokens==total.tokens && (local.measured>0 || total.measured==0)) {continue}
            rows[hour]=total
        }
        return rows
    }
}

typealias ProviderHistory = [ProviderID:[Int:ProviderBucket]]

extension ProviderEvent {
    static func deepID(_ id:String)->String {
        "deepseek:"+Data(SHA256.hash(data:Data(id.utf8)).prefix(16)).base64EncodedString()
    }
    var usable:Bool {
        guard !id.isEmpty,id.utf8.count<=512,
              date.timeIntervalSince1970>=946684800,date.timeIntervalSinceNow<300,
              (1...1_000_000_000_000).contains(total) else {return false}
        for n in [input,output,hit,miss].compactMap({$0}) where !(0...total).contains(n) {return false}
        if let h=hit,let m=miss,h+m>total || (input != nil && h+m != input) {return false}
        return true
    }
    static func buckets(_ events:[Self],calendar:Calendar = .current)->[Int:ProviderBucket] {
        var seen=Set<String>(), out=[Int:ProviderBucket](), sum=0
        for e in events.reversed() where e.usable && seen.insert(e.id).inserted {
            guard sum<=1_000_000_000_000_000-e.total,
                  let start=calendar.dateInterval(of:.hour,for:e.date)?.start else {continue}
            sum+=e.total
            out[Int(start.timeIntervalSince1970),default:ProviderBucket()].add(e)
        }
        return out
    }
}
