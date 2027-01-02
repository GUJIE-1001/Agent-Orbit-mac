import Foundation

// US individual web prices for a standard monthly subscription. A local
// suggestion never records a charge, guesses a discount or changes settings.
struct PlanFee:Equatable {
    let plan:String
    let usd:Double

    static func native(_ agent:Agent,quota:Quota?,sidebar:Quota.PersonalTier?=nil,gemini:Quota?=nil,now:Date=Date())->Self? {
        // Share only the Google AI plan and price. Quotas, dates and
        // reset schedules stay attached to their individual clients.
        if agent == .antigravity,let gemini,let shared=native(.gemini,quota:gemini,now:now) {
            return shared
        }
        let current=quota.flatMap { q -> Quota? in
            let age=now.timeIntervalSince(q.date)
            guard age>=(-60),age<=7*86400 else {return nil}
            let limits=[q.primary,q.week].compactMap{$0}
            guard limits.isEmpty ? age<900:limits.contains(where:{$0.reset>now}) else {return nil}
            return q
        }
        let plan=current?.plan
        switch agent {
        case .openAI:
            // https://openai.com/index/introducing-chatgpt-go/
            // https://help.openai.com/en/articles/9793128-about-chatgpt-pro-tiers
            switch (plan,current?.personalTier) {
            case ("Go",.go),("Go",nil):return Self(plan:"ChatGPT Go",usd:8)
            case ("Plus",.plus),("Plus",nil):return Self(plan:"ChatGPT Plus",usd:20)
            case ("Pro",.pro100):return Self(plan:"ChatGPT Pro 100",usd:100)
            case ("Pro",.pro200):return Self(plan:"ChatGPT Pro 200",usd:200)
            case ("Pro",.pro500):return Self(plan:"ChatGPT Pro 500",usd:500)
            default:return nil
            }
        case .claude:
            // https://claude.com/pricing
            // https://support.claude.com/en/articles/17728952-what-is-the-ultra-plan
            // An old Max 20x label is now Ultra. Keep the original display
            // and ledger name independent of the US reference price.
            var tier=current?.personalTier
            if let sidebar {
                if tier==nil || tier == .claudeMax {tier=sidebar}
                else if sidebar != tier && !(sidebar == .claudeMax && (tier == .claudeMax5 || tier == .claudeMax20)) {
                    return nil
                }
            }
            switch (plan,tier) {
            case ("Pro",nil),("Pro",.claudePro),(nil,.claudePro):return Self(plan:"Claude Pro",usd:20)
            case ("Max",.claudeMax),("Max",.claudeMax5),(nil,.claudeMax),(nil,.claudeMax5):
                return Self(plan:"Claude Max",usd:100)
            case ("Max",.claudeMax20),(nil,.claudeMax20),("Ultra",.claudeUltra),("Ultra",nil),(nil,.claudeUltra):
                return Self(plan:"Claude Ultra",usd:200)
            default:return nil
            }
        case .gemini,.antigravity:
            // https://gemini.google/us/subscriptions/?hl=en
            guard current?.personalTier==nil else {return nil}
            switch plan {
            case "Plus":return Self(plan:"Google AI Plus",usd:4.99)
            case "Pro":return Self(plan:"Google AI Pro",usd:19.99)
            case "Ultra 5×":return Self(plan:"Google AI Ultra 5×",usd:99.99)
            case "Ultra 20×":return Self(plan:"Google AI Ultra 20×",usd:199.99)
            default:return nil
            }
        }
    }

    static func provider(_ id:ProviderID,plan:String?)->Self? {
        // A provider name, "Web", an API balance or a local event never
        // establishes membership. Only explicit personal tier labels qualify.
        switch (id,plan) {
        // https://docs.github.com/en/copilot/get-started/plans
        case (.copilot,"Copilot Pro"),(.copilot,"GitHub Copilot Pro"):return Self(plan:"GitHub Copilot Pro",usd:10)
        case (.copilot,"Copilot Pro+"),(.copilot,"GitHub Copilot Pro+"):return Self(plan:"GitHub Copilot Pro+",usd:39)
        case (.copilot,"Copilot Max"),(.copilot,"GitHub Copilot Max"):return Self(plan:"GitHub Copilot Max",usd:100)
        // https://grok.com/pricing
        case (.grok,"Grok Plus"):return Self(plan:"Grok Plus",usd:8)
        case (.grok,"Grok Premium"):return Self(plan:"Grok Premium",usd:30)
        case (.grok,"Grok Super"):return Self(plan:"Grok Super",usd:100)
        case (.grok,"Grok Ultra"):return Self(plan:"Grok Ultra",usd:200)
        default:return nil
        }
    }
}
