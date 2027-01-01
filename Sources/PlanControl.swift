import Foundation

// Only labels of status controls, buttons and meters enter this parser.
// Keep numeric results only. Require a period, explicit direction and %, or
// a labelled balance and currency. Ignore free-form text and context meters.
struct PlanControl {
    private static let cash=try! NSRegularExpression(pattern:
        #"^(?:api\s*)?(?:可用余额|账户余额|剩余余额|余额|available balance|account balance|balance)\s*[:：]?\s*(¥|￥|\$|cny|usd)\s*(-?\d{1,10}(?:\.\d{1,9})?)$"#)
    private static let quota=try! NSRegularExpression(pattern:
        #"^(5\s*(?:h|hours?|小时)|本周|每周|周|weekly|7\s*(?:d|days?|天)|今日|每日|daily|本月|每月|monthly)\s*(?:额度|限额|用量|quota|limit)?\s*[:：·]?\s*(?:(已用|已使用|剩余|可用|used|remaining|left)\s*[:：]?\s*)?(\d{1,3}(?:\.\d{1,4})?)\s*[%％]\s*(已用|已使用|剩余|可用|used|remaining|left)?(?:\s*[,，·|]?\s*(?:resets? in\s*)?((?:\d{1,2}\s*(?:天|d|days?)\s*)?(?:\d{1,2}\s*(?:小时|h|hours?)\s*)?(?:\d{1,2}\s*(?:分钟|m|minutes?))?)\s*(?:后重置|后刷新)?)?$"#)
    private static let duration=try! NSRegularExpression(pattern:#"(\d{1,2})\s*(天|d|小时|h|分钟|m)"#)
    private var windows=[Int:ProviderWindow]()
    private var balance:Double?,currency:String?
    private var conflict=false
    private func fields(_ regex:NSRegularExpression,_ s:String)->[String]? {
        guard let match=regex.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)) else {return nil}
        return (1..<match.numberOfRanges).map {index in
            guard let range=Range(match.range(at:index),in:s) else {return ""}
            return String(s[range])
        }
    }
    mutating func add(_ raw:String,now:Date) {
        guard !conflict,raw.utf8.count<=140 else {return}
        let percent=raw.contains("%") || raw.contains("％")
        guard percent || raw.contains("余额") || raw.localizedCaseInsensitiveContains("balance") else {return}
        let s=raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if !percent {
            guard let f=fields(Self.cash,s),let amount=Double(f[1]),amount.isFinite else {return}
            let code=["$","usd"].contains(f[0]) ? "USD":"CNY"
            if let balance,balance != amount || currency != code {conflict=true;return}
            balance=amount;currency=code
            return
        }
        guard let f=fields(Self.quota,s),f[1].isEmpty != f[3].isEmpty,
              let pct=Double(f[2]),(0...100).contains(pct) else {return}
        let window:Int
        if f[0].hasPrefix("5") {window=300}
        else if ["今日","每日","daily"].contains(f[0]) {window=1440}
        else if ["每月","本月","monthly"].contains(f[0]) {window=43200}
        else {window=10080}
        let used=["已用","已使用","used"].contains(f[1]+f[3]) ? pct:100-pct
        var reset:Date?
        if !f[4].isEmpty,(s.contains("后重置") || s.contains("后刷新") || s.contains("reset")) {
            let time=f[4]
            var minutes=0
            for hit in Self.duration.matches(in:time,range:NSRange(time.startIndex...,in:time)) {
                guard let amount=Range(hit.range(at:1),in:time),let tag=Range(hit.range(at:2),in:time),
                      let n=Int(time[amount]) else {continue}
                switch time[tag] {
                case "d","天":minutes+=1440*n
                case "h","小时":minutes+=60*n
                default:minutes+=n
                }
            }
            if minutes>0,minutes<=window+1 {
                reset=Date(timeIntervalSince1970:(floor(now.timeIntervalSince1970/60)+Double(minutes))*60)
            }
        }
        if let prior=windows[window] {
            if prior.usedPercent != used {conflict=true;return}
            if prior.reset != nil {return}
        }
        windows[window]=ProviderWindow(minutes:window,usedPercent:used,reset:reset)
    }
    func reading(now:Date)->ProviderReading? {
        guard !conflict,!windows.isEmpty || balance != nil else {return nil}
        return ProviderReading(windows:windows.values.sorted{$0.minutes<$1.minutes},
                               balance:balance,currency:currency,date:now)
    }
}
