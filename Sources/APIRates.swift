import Foundation

// A current-price comparison, never a bill. USD per million text tokens.
// Highest ordinary text rate (output) at standard speed and regular
// context. No long-context surcharges, premium routing or discounts.
enum APIRates {
    static let version="2027-01-02.5"
    struct Rate {
        let brand:String
        let peak:Double
    }
    static let sources=[
        "OpenAI":"https://developers.openai.com/api/docs/pricing",
        "Cursor":"https://cursor.com/blog/composer-2-5",
        "Baidu":"https://cloud.baidu.com/doc/qianfan-docs/s/Jm8r1826a",
        "Anthropic":"https://platform.claude.com/docs/en/about-claude/pricing",
        "Google":"https://cloud.google.com/model-garden/pricing",
        "DeepSeek":"https://api-docs.deepseek.com/quick_start/pricing/",
        "Kimi":"https://platform.kimi.ai/docs/pricing/chat",
        "MiniMax":"https://platform.minimax.io/docs/pricing/overview",
        "Z.ai":"https://docs.z.ai/guides/overview/pricing",
        "xAI":"https://docs.grok.com/developers/models",
        "Qwen":"https://www.alibabacloud.com/help/en/model-studio/model-pricing",
        "ByteDance":"https://docs.byteplus.com/en/docs/ModelArk/model-pricing",
        "Hunyuan":"https://www-sg.tencentcloud.com/document/product/266/14666"
    ]
    static let table:[String:Rate] = {
        var result=[String:Rate]()
        func group(_ brand:String,_ prices:[(Double,String)]) {
            for (price,keys) in prices {
                for key in keys.split(separator:" ") {result[String(key)]=Rate(brand:brand,peak:price)}
            }
        }
        // https://developers.openai.com/api/docs/pricing.md and /api/docs/models/{id}
        group("OpenAI",[
            (40,"gpt-6.3-astra gpt-6.2-astra"),(50,"gpt-6-astra"),
            (10,"gpt-6.2-sol gpt-6.1-sol gpt-6-sol"),(5,"gpt-6.1-terra"),(0.50,"gpt-6-luna"),
            (30,"gpt-5.6-sol gpt-5.5"),(12,"gpt-5.6-terra"),(1.2,"gpt-5.6-luna"),
            (180,"gpt-5.5-pro gpt-5.4-pro"),(15,"gpt-5.4"),(4.5,"gpt-5.4-mini"),(1.25,"gpt-5.4-nano"),
            (14,"gpt-5.3-codex gpt-5.2-codex gpt-5.2"),(168,"gpt-5.2-pro"),
            (10,"gpt-5.1-codex gpt-5.1-codex-max gpt-5.1 gpt-5-codex"),(2,"gpt-5.1-codex-mini"),
            (8,"gpt-4.1"),(1.6,"gpt-4.1-mini"),(10,"gpt-4o"),(0.6,"gpt-4o-mini")])
        // ERNIE 5.1 standard <=32K output CNY 0.018/1K. CFETS central parity
        // https://www.chinamoney.com.cn/chinese/ccprnoticecontent/index.html?searchDate=2026-12-31
        group("Baidu",[(18.0/6.6988,"ernie-5.1")])
        // Standard variants. Composer 2 also documented at https://cursor.com/blog/composer-2
        group("Cursor",[(2.5,"composer-2.5 composer-2")])
        group("Anthropic",[
            (40,"claude-fable-5-2 claude-mythos-5-2"),(50,"claude-fable-5-1 claude-mythos-5-1 claude-fable-5 claude-mythos-5"),
            (20,"claude-opus-5-6 claude-opus-5-5"),(25,"claude-opus-5 claude-opus-4-8 claude-opus-4-7 claude-opus-4-6 claude-opus-4-5"),
            (75,"claude-opus-4-1 claude-opus-4"),(10,"claude-sonnet-5-6 claude-sonnet-5-5 claude-sonnet-5"),
            (15,"claude-sonnet-4-6 claude-sonnet-4-5 claude-sonnet-4"),(0.5,"claude-haiku-5-5"),(5,"claude-haiku-4-5")])
        // Global rates. Additional reference https://ai.google.dev/gemini-api/docs/pricing
        group("Google",[(20,"gemini-4-carbon gemini-4-argon"),(15,"gemini-4-neon"),
            (7.5,"gemini-helium gemini-4-hydrogen gemini-3.8-flash gemini-3.7-flash gemini-3.6-flash"),
            (9,"gemini-3.5-flash"),(2.5,"gemini-3.5-flash-lite gemini-2.5-flash"),
            (1.5,"gemini-3.1-flash-lite"),(12,"gemini-3.1-pro-preview gemini-3.1-pro-preview-customtools"),
            (3,"gemini-3-flash-preview"),(10,"gemini-2.5-pro"),(0.4,"gemini-2.5-flash-lite")])
        // Peak hours
        group("DeepSeek",[(3.96,"deepseek-v4-pro deepseek-v4-pro-0813"),
            (1.2,"deepseek-flash deepseek-v4-flash deepseek-v4.1-flash-1214 deepseek-v4-flash-vision-exp")])
        group("Kimi",[(1.2,"kimi-k3.2-flash"),(10,"kimi-k3.1-pro"),(20,"kimi-k3.1-pro-highspeed"),
            (15,"kimi-k3"),(4,"kimi-k2.6 kimi-k2.7-code"),(8,"kimi-k2.7-code-highspeed")])
        group("MiniMax",[(3.1,"minimax-m4"),(6.2,"minimax-m4-highspeed"),(0.6,"minimax-m3.1-flash")])
        group("Z.ai",[(4.4,"glm-5.4 glm-5.3 glm-5.2 glm-5.1"),(3.2,"glm-5"),(0.5,"glm-5.3-flash"),
            (1.25,"glm-5.3-flashx glm-5.3-flashx-legal"),(2.2,"glm-4.7 glm-4.6"),(1.1,"glm-4.5-air")])
        // https://docs.grok.com/developers/models.md (list price)
        group("xAI",[(6,"grok-5-beta grok-4.7 grok-4.6 grok-4.5"),
            (2.5,"grok-4.3 grok-4.20 grok-4.20-multi-agent-0309 grok-4.20-0309-reasoning grok-4.20-0309-non-reasoning")])
        // International
        group("Qwen",[(4.5,"qwen4-max"),(6,"qwen3.8-max qwen3.8-max-0902"),(3,"qwen3.6-plus"),
            (0.36,"qwen4-35b-a3b"),(0.47,"qwen3.8-flash"),(1.6,"qwen3.7-plus"),
            (0.13,"qwen3.7-flash"),(1.5,"qwen3.6-flash qwen3-coder-flash"),
            (7.5,"qwen3.7-max qwen3.7-max-preview"),(6.4,"qwen-max")])
        group("ByteDance",[(2.5,"dola-seed-2-1-turbo-260628"),(3,"seed-2-0-pro-260328 seed-2-0-code-preview-260328"),
            (2,"seed-2-0-lite-260428"),(0.4,"seed-2-0-mini-260428")])
        group("Hunyuan",[(2.501,"hunyuan-4 hunyuan-4-preview"),(0.528,"hunyuan-3"),(0.615,"hunyuan-3-preview")])
        return result
    }()
    static let peaks=table.values.reduce(into:[String:Double]()){$0[$1.brand]=max($0[$1.brand] ?? 0,$1.peak)}
    static let maximum=peaks.values.max()!
    typealias Quote=(id:String,peak:Double)
    static func canonical(_ model:String?)->String? {quote(model)?.id}
    static func quote(_ model:String?)->Quote? {
        guard let model,!model.isEmpty,model.utf8.count<=160 else {return nil}
        if let rate=table[model] {return (model,rate.peak)}
        var id=model.lowercased()
        if id != model,let rate=table[id] {return (id,rate.peak)}
        if let slash=id.firstIndex(of:"/") {
            guard ["openai","anthropic","google","deepseek","moonshotai","x-ai","z-ai","minimax","baidu","cursor","qwen","bytedance","tencent"].contains(String(id[..<slash])) else {return nil}
            id=String(id[id.index(after:slash)...])
        }
        if id.hasSuffix("[1m]") {id.removeLast(4)}
        if id.hasPrefix("claude-") {
            id=id.replacingOccurrences(of:".",with:"-")
            if let suffix=id.split(separator:"-").last,suffix.count==8,suffix.hasPrefix("20"),suffix.allSatisfy(\.isNumber) {id.removeLast(9)}
        } else if id.hasPrefix("gpt-"),id.count>11 {
            let suffix=id.suffix(11)
            if suffix.hasPrefix("-20"),suffix.filter(\.isNumber).count==8,suffix.filter({$0=="-"}).count==3 {id.removeLast(11)}
        }
        return table[id].map{(id,$0.peak)}
    }
}

// Store only the identified part at ingestion. The service of record is
// established after source deduplication, where the residual is valued once.
struct APITally:Codable,Equatable {
    var priced=0
    var dollars=0.0
    static func +(lhs:Self,rhs:Self)->Self {
        Self(priced:lhs.priced+rhs.priced,dollars:lhs.dollars+rhs.dollars)
    }
    mutating func add(model:String?,tokens:Int) {
        add(quote:APIRates.quote(model),tokens:tokens)
    }
    mutating func add(quote:APIRates.Quote?,tokens:Int) {
        guard tokens>0,let rate=quote else {return}
        priced+=tokens
        dollars+=Double(tokens)*rate.peak/1e6
    }
}
