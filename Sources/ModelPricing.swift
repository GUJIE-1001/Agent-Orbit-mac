import Foundation

// Every recorded token is valued exactly once. A missing model or split
// can change the reference rate, never the number of tokens included.
enum ModelPricing {
    // A reference model is a valuation choice, never model attribution.
    // Keep multi-provider tools on an explicit general-purpose benchmark.
    static func reference(_ card:ServiceCard)->String {
        switch card {
        case .native(.openAI):return "gpt-6.3-astra"
        case .native(.claude):return "claude-fable-5-2"
        case .native(.gemini),.native(.antigravity):return "gemini-4-carbon"
        case .provider(.deepseek):return "deepseek-v4.1-flash-1214"
        case .provider(.grok):return "grok-4.7"
        case .provider(.glm):return "glm-5.4"
        case .provider(.kimi):return "kimi-k3.2-flash"
        case .provider(.minimax):return "minimax-m4"
        case .provider(.qwen):return "qwen4-max"
        case .provider(.doubao):return "dola-seed-2-1-turbo-260628"
        case .provider(.tencent):return "hunyuan-4"
        case .provider(.baidu):return "ernie-5.1"
        case .provider(.cursor):return "composer-2.5"
        default:return "gpt-6.2-sol"
        }
    }
    static func fallback(_ card:ServiceCard)->Double {APIRates.table[reference(card)]!.peak}
    static func estimate(_ row:UsageFact)->Double? {
        var value=Value()
        value.add(row)
        return value.dollars
    }
    static func money(_ value:Double?)->String {
        guard let value else {return "—"}
        return value>0 && value<0.01 ? "<$0.01":String(format:"$%.2f",value)
    }
    static func compact(_ value:Double?)->String? {
        guard let value else {return nil}
        if value>0 && value<0.01 {return "<$0.01"}
        for (scale,suffix) in [(1e9,"B"),(1e6,"M"),(1e3,"K")] where value>=scale*10 {
            return String(format:"$%.1f",value/scale)+suffix
        }
        return money(value)
    }
    struct Value {
        var tokens=0,fallbackTokens=0
        var dollars:Double?
        var fee:Double?
        var activeMonths=Set<Date>()
        var multiple:Double? {
            guard let fee,fee>0,fee.isFinite,let dollars else {return nil}
            return dollars/fee
        }
        mutating func add(_ row:UsageFact) {
            add(row,quote:APIRates.quote(row.model))
        }
        fileprivate mutating func add(_ row:UsageFact,quote:APIRates.Quote?) {
            var api=row.api ?? APITally()
            if row.api==nil {api.add(quote:quote,tokens:row.tokens)}
            merge(row.service,row.tokens,api)
        }
        mutating func merge(_ service:ServiceCard,_ count:Int,_ api:APITally) {
            guard count>=0 else {return}
            let tally=(0...count).contains(api.priced) ? api:APITally()
            let missing=count-tally.priced
            tokens+=count
            fallbackTokens+=missing
            dollars=(dollars ?? 0)+tally.dollars+(missing==0 ? 0:Double(missing)*fallback(service)/1e6)
        }
        var money:String {ModelPricing.money(dollars)}
        var ratio:String {multiple.map{$0>0 && $0<0.01 ? "<0.01×":String(format:"%.2f×",$0)} ?? "—"}
        var delta:String {
            guard let fee,let dollars else {return "—"}
            let d=dollars-fee
            return (d>0 ? "+":d<0 ? "−":"")+ModelPricing.money(abs(d))
        }
    }
    // Keep repeated provider prefixes and dated model aliases local to one
    // report. Only public model IDs and the totals survive this calculation.
    struct Ledger {
        var values=[ServiceCard:Value]()
        private var known=[String:APIRates.Quote]()
        @discardableResult mutating func add(_ row:UsageFact)->String? {
            var quote:APIRates.Quote?
            if let raw=row.model,raw.utf8.count<=160 {
                if let hit=known[raw] {quote=hit}
                else {
                    quote=APIRates.quote(raw)
                    if known.count<128 {known[raw]=quote}
                }
            }
            values[row.service,default:Value()].add(row,quote:quote)
            return quote?.id
        }
    }
    static func values(_ facts:[UsageFact],countMonths:Bool=false,calendar:Calendar = .current)->[ServiceCard:Value] {
        var ledger=Ledger()
        var month:DateInterval?
        for fact in facts {
            ledger.add(fact)
            if countMonths,fact.tokens>0,let start=calendar.reviewStart(.month,for:fact.date,reusing:&month) {
                ledger.values[fact.service]?.activeMonths.insert(start)
            }
        }
        return ledger.values
    }
}

// Calendar-to-date, independent of both rolling Recap and the chart.
enum SubscriptionPeriod:CaseIterable {
    case week,month,year,all
    var title:String {
        switch self {
        case .week:return tr("本周","This week")
        case .month:return tr("本月","This month")
        case .year:return tr("今年","This year")
        case .all:return tr("全部","All time")
        }
    }
    func range(now:Date=Date(),calendar c:Calendar = .current)->DateInterval {
        let today=c.startOfDay(for:now),end=c.date(byAdding:.day,value:1,to:today)!
        let start:Date
        switch self {
        case .week:start=c.date(byAdding:.day,value:-((c.component(.weekday,from:today)+5)%7),to:today)!
        case .month:start=c.dateInterval(of:.month,for:today)!.start
        case .year:start=c.dateInterval(of:.year,for:today)!.start
        case .all:start = .distantPast
        }
        return DateInterval(start:start,end:end)
    }

    // Compare with the current plan. Historical payments aren't available.
    // Divide each local day by the length of its own month, even across DST.
    func estimatedFee(monthly:Double?,range:DateInterval,months:Set<Date>,calendar c:Calendar = .current)->Double? {
        guard let monthly else {return nil}
        switch self {
        case .month:return monthly
        case .year,.all:return months.isEmpty ? nil:monthly*Double(months.count)
        case .week:
            var cost=0.0,day=range.start
            while day<range.end {
                cost+=monthly/Double(c.range(of:.day,in:.month,for:day)!.count)
                day=c.date(byAdding:.day,value:1,to:day)!
            }
            return cost
        }
    }

    // Keep distinct token and API totals in the two Google rows. In the
    // unfiltered table their shared plan has a single comparison on Gemini.
    func comparison(for card:ServiceCard,values:[ServiceCard:ModelPricing.Value],monthly:Double?,
                    range:DateInterval,combined:Bool)->ModelPricing.Value? {
        var result=values[card] ?? ModelPricing.Value()
        if combined {
            if card == .native(.antigravity) {return nil}
            if card == .native(.gemini),let other=values[.native(.antigravity)],let dollars=other.dollars {
                result.dollars=(result.dollars ?? 0)+dollars
                result.activeMonths.formUnion(other.activeMonths)
            }
        }
        result.fee=estimatedFee(monthly:monthly,range:range,months:result.activeMonths)
        return result
    }
}

enum SubscriptionFees {
    static func key(_ card:ServiceCard)->String {"orbit.localMonthlyUSD."+card.key}
    static func parse(_ raw:String)->Double? {
        let clean=raw.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        guard clean.range(of:#"^[0-9]{1,7}(\.[0-9]{1,2})?$"#,options:.regularExpression) != nil,
              let fee=Double(clean),fee>0 else {return nil}
        return fee
    }
    static func value(_ card:ServiceCard,store:UserDefaults = .standard)->Double? {
        func read(_ card:ServiceCard)->Double? {
            let fee=store.double(forKey:key(card))
            return fee.isFinite && fee>0 ? fee:nil
        }
        if card == .native(.gemini) || card == .native(.antigravity) {
            return read(.native(.gemini)) ?? read(.native(.antigravity))
        }
        return read(card)
    }
    static func set(_ fee:Double?,for card:ServiceCard,store:UserDefaults = .standard) {
        let google=card == .native(.gemini) || card == .native(.antigravity)
        let primary=key(google ? .native(.gemini):card)
        if let fee {store.set(fee,forKey:primary)}
        else {
            store.removeObject(forKey:primary)
            if google {store.removeObject(forKey:key(.native(.antigravity)))}
        }
    }
}
