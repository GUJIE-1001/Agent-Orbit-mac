import Foundation

enum RecapPeriod:Int,CaseIterable {
    case week,month,year,all
    var title:String {
        switch self {
        case .week:return tr("近 7 天","7 days")
        case .month:return tr("近 30 天","30 days")
        case .year:return tr("近一年","Past year")
        case .all:return tr("全部","All time")
        }
    }
    func range(now:Date=Date(),calendar c:Calendar = .current)->DateInterval {
        let end=c.date(byAdding:.day,value:1,to:c.startOfDay(for:now))!
        let start:Date
        switch self {
        case .week:start=c.date(byAdding:.day,value:-7,to:end)!
        case .month:start=c.date(byAdding:.day,value:-30,to:end)!
        case .year:start=c.date(byAdding:.year,value:-1,to:end)!
        case .all:start = .distantPast
        }
        return DateInterval(start:start,end:end)
    }
}

// This private index lives only while the page is open. It cannot be passed to
// the PNG renderer. Paths are only used by the local Git scan for this period.
struct RecapHighlights {
    let paths:[String]
    let favorite:String?
    let favoriteTokens:Int?
    init(_ projects:[UsageFact]) {
        var counts=[String:Int]()
        for row in projects {if let path=row.path {counts[path,default:0]+=row.tokens}}
        let ranked=counts.lazy.filter{$0.value>0}.sorted{$0.value==$1.value ? $0.key<$1.key:$0.value>$1.value}
        paths=ranked.map(\.key)
        favorite=paths.first.map{($0 as NSString).lastPathComponent}
        favoriteTokens=ranked.first?.value
    }
}

// This is the entire export boundary. No raw log records, paths, account
// fields or free-form strings enter the renderer. Unknown model IDs are omitted.
struct RecapSummary {
    let period:RecapPeriod
    let tokens:Int?
    let streak:Int
    let activeDays:Int
    let cache:CacheSample
    let services:[(card:ServiceCard,tokens:Int)]
    let topModel:String?
    let topTokens:Int?
    let logoNames:[String]
    let peakDay:Date?
    let peakTokens:Int?
    let dollars:Double?
    let fallbackTokens:Int
    let days:[Int?]
    let mondayOffset:Int
    let start:Date,end:Date
    let multiple:Double?
    init(_ facts:[UsageFact],period:RecapPeriod,now:Date=Date(),calendar c:Calendar = .current,
         fee:(ServiceCard)->Double?={_ in nil}) {
        self.period=period
        let range=period.range(now:now,calendar:c)
        var daily=[Date:Int](),models=[String:Int](),sample=CacheSample()
        var ledger=ModelPricing.Ledger(),day:DateInterval?
        for fact in facts where fact.date>=range.start && fact.date<range.end {
            let date=c.reviewStart(.day,for:fact.date,reusing:&day) ?? c.startOfDay(for:fact.date)
            daily[date,default:0]+=fact.tokens
            if let id=ledger.add(fact) {models[id,default:0]+=fact.tokens}
            if let value=fact.cache {sample=sample+value}
        }
        let values=ledger.values
        let today=c.startOfDay(for:now)
        let first=period == .all ? daily.keys.min() ?? today:range.start
        start=first;end=today
        mondayOffset=(c.component(.weekday,from:first)+5)%7
        let n=(c.dateComponents([.day],from:first,to:today).day ?? 0)+1
        var history=[Int?](),longest=0,current=0,active=0
        for i in 0..<n {
            let day=c.date(byAdding:.day,value:i,to:first)!
            let amount=daily[day]
            history.append(amount)
            if let amount,amount>0 {current+=1;active+=1;longest=max(longest,current)}
            else {current=0}
        }
        days=history;streak=longest;activeDays=active;cache=sample
        services=values.map{(card:$0.key,tokens:$0.value.tokens)}.sorted {
            $0.tokens==$1.tokens ? $0.card.key<$1.card.key:$0.tokens>$1.tokens
        }
        tokens=services.isEmpty ? nil:services.reduce(0){$0+$1.tokens}
        let top=models.lazy.filter{$0.value>0}.max{$0.value==$1.value ? $0.key>$1.key:$0.value<$1.value}
        topModel=top?.key
        topTokens=top?.value
        logoNames=Self.logos(services:services,models:models)
        let peak=daily.lazy.filter{$0.value>0}.max{$0.value==$1.value ? $0.key>$1.key:$0.value<$1.value}
        peakDay=peak?.key;peakTokens=peak?.value
        let price=values.values.reduce(0){$0+($1.dollars ?? 0)}
        dollars=values.isEmpty ? nil:price
        fallbackTokens=values.values.reduce(0){$0+$1.fallbackTokens}
        // A shared Google subscription covers two independent quota pools.
        // All of their tokens count, but only one monthly fee does.
        var fees=0.0
        if period == .month {
            let shared=(values[.native(.gemini)]?.tokens ?? 0)>0 && (values[.native(.antigravity)]?.tokens ?? 0)>0
            for (service,value) in values where value.tokens>0 {
                if shared && service == .native(.antigravity) {continue}
                let price=fee(service) ?? (shared && service == .native(.gemini) ? fee(.native(.antigravity)):nil)
                guard let monthly=price,monthly.isFinite,monthly>0 else {fees=0;break}
                fees+=monthly
            }
        }
        multiple=fees>0 && price>0 ? price/fees:nil
    }

    // Every active client has a bundled icon, even when its ledger only has
    // hourly totals. Fill spare positions with additional verified model
    // families from that period. Never use a raw model ID as an asset path.
    private static func logos(services:[(card:ServiceCard,tokens:Int)],models:[String:Int])->[String] {
        var names=[String]()
        for item in services where item.tokens>0 {
            let name=item.card == .native(.openAI) ? "openai-white":item.card.key.lowercased()
            if !names.contains(name) {names.append(name)}
            if names.count==5 {return names}
        }
        let icons=["OpenAI":"openai-white","Anthropic":"claude","Google":"gemini","xAI":"grok",
                   "Kimi":"kimi","MiniMax":"minimax","DeepSeek":"deepseek","Z.ai":"glm",
                   "Qwen":"qwen","ByteDance":"doubao","Hunyuan":"tencent","Baidu":"baidu","Cursor":"cursor"]
        var extra=[String:Int]()
        for (model,n) in models where n>0 {
            guard let brand=APIRates.table[model]?.brand,let name=icons[brand],!names.contains(name) else {continue}
            extra[name,default:0]+=n
        }
        let ranked=extra.sorted{$0.value==$1.value ? $0.key<$1.key:$0.value>$1.value}
        return names+ranked.prefix(5-names.count).map(\.key)
    }
}
