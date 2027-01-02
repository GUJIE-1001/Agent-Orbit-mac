import Foundation

func planFeeTests(_ check:(Bool,String)->Void) {
    let now=Date(timeIntervalSince1970:floor(Date().timeIntervalSince1970)),end=now.addingTimeInterval(3600)
    let limit:JSON=["usedPercent":20,"resetsAt":end.timeIntervalSince1970]
    func codex(_ plan:String,_ extra:JSON=[:])->Quota? {
        let row:JSON=["limitId":"codex","primary":limit,"planType":plan]
        return Quota.parse(row.merging(extra){_,new in new},date:now)
    }
    let tiers:[(String,Double)]=[("prolite",100),("pro_lite",100),("pro_5x",100),("pro_100",100),
        ("pro",200),("pro_20x",200),("Pro 200",200),("promax",500),("pro_500",500)]
    check(tiers.allSatisfy{key,fee in
        let q=codex(key)
        return q?.plan=="Pro" && q?.limits(.openAI).isEmpty==true && PlanFee.native(.openAI,quota:q)?.usd==fee
    },"Codex structured Pro tiers retain the compact badge and map to distinct monthly prices")
    let plus=PlanFee.native(.openAI,quota:codex("plus"))
    check(plus?.usd==20 && PlanFee.native(.openAI,quota:codex("go"))?.usd==8 &&
          PlanFee.native(.openAI,quota:Quota(date:now,plan:"Pro"))==nil &&
          PlanFee.native(.openAI,quota:codex("pro",["plan_type":"prolite"]))==nil &&
          PlanFee.native(.openAI,quota:codex("plus",["billing_period":"annual"]))==nil &&
          ["Free","Business","self_serve_business_prolite","Claude Pro","ChatGPT Pro","Pro+","P L-U S","Plus annual"].allSatisfy{
              PlanFee.native(.openAI,quota:codex($0))==nil
          },"Free, business, conflicting, annual and ambiguous ChatGPT labels stay unpriced")

    func claude(_ fields:JSON)->Quota? {
        Quota.parse(fields.merging(["seven_day":limit]){$1},date:now,claude:true)
    }
    let max20=claude(["subscription_type":"max","rate_limit_tier":"default_claude_max_20x"])
    let max5=claude(["subscription_type":"max_5x"])
    check(max20?.plan=="Max" && max5?.plan=="Max" && PlanFee.native(.claude,quota:max20)?.usd==200 &&
          PlanFee.native(.claude,quota:max5)?.usd==100 &&
          PlanFee.native(.claude,quota:claude(["plan":"Ultra"]))?.usd==200 &&
          PlanFee.native(.claude,quota:claude(["plan":"Pro"]))?.usd==20 &&
          PlanFee.native(.claude,quota:nil,sidebar:.claudeMax20)?.usd==200 &&
          PlanFee.native(.claude,quota:max20,sidebar:.claudeMax5)==nil &&
          PlanFee.native(.claude,quota:claude(["plan":"pro","billingCycle":"yearly"]))==nil,
          "Claude preserves legacy badges, distinguishes exact Max tiers and rejects conflicting or yearly data")
    func google(_ name:String,_ agent:Agent = .gemini)->PlanFee? {
        PlanFee.native(agent,quota:Quota(date:now,plan:GeminiBasis.plan(name)))
    }
    check(google("Plus")?.usd==4.99 && google("Google AI Pro")?.usd==19.99 &&
          google("Ultra 5x")?.usd==99.99 && google("Ultra 20×",.antigravity)?.usd==199.99 &&
          google("Ultra")==nil && google("Free")==nil && PlanFee.native(.antigravity,quota:nil)==nil &&
          PlanFee.native(.gemini,quota:codex("plus"))==nil &&
          PlanFee.native(.openAI,quota:codex("plus"),now:end)==nil &&
          PlanFee.native(.claude,quota:Quota(date:now,plan:"Pro"),now:end)==nil,
          "Google AI tiers require explicit evidence and expired plans cannot supply a monthly fee")
    let gemini=Quota(date:now,plan:"Pro")
    let gravity=Quota(date:now,plan:"Plus")
    check(PlanFee.native(.antigravity,quota:nil,gemini:gemini)==google("Pro") &&
          PlanFee.native(.antigravity,quota:gravity,gemini:gemini)==google("Pro") &&
          PlanFee.native(.antigravity,quota:nil,gemini:gemini,now:end)==nil &&
          PlanFee.native(.antigravity,quota:gravity)==google("Plus"),
          "Antigravity uses the current Gemini subscription when available, retaining its own fallback")
    check(PlanFee.provider(.copilot,plan:"GitHub Copilot Pro+")?.usd==39 &&
          PlanFee.provider(.grok,plan:"Grok Super")?.usd==100 &&
          PlanFee.provider(.cursor,plan:"Copilot Pro")==nil && PlanFee.provider(.copilot,plan:"Pro")==nil &&
          PlanFee.provider(.grok,plan:"Grok")==nil && ProviderID.allCases.allSatisfy{
              PlanFee.provider($0,plan:"Web")==nil && PlanFee.provider($0,plan:nil)==nil
          },"Local availability, generic badges and another service's plan never establish personal fees")

    let suite="local.orbit.fee-fixture."+UUID().uuidString
    let isolated=UserDefaults(suiteName:suite)!
    defer {isolated.removePersistentDomain(forName:suite)}
    let card=ServiceCard.native(.openAI),key=SubscriptionFees.key(card)
    func resolved()->Double? {SubscriptionFees.value(card,store:isolated) ?? plus?.usd}
    isolated.set(18.50,forKey:key)
    let manual=resolved()
    isolated.removeObject(forKey:key)
    check(manual==18.50 && resolved()==20 && isolated.object(forKey:key)==nil,
          "A local override wins until cleared and an automatic price is never saved as user input")
    let g=ServiceCard.native(.gemini),ag=ServiceCard.native(.antigravity)
    isolated.set(14.20,forKey:SubscriptionFees.key(ag))
    let previous=SubscriptionFees.value(g,store:isolated)
    SubscriptionFees.set(22,for:ag,store:isolated)
    let shared=[g,ag].allSatisfy{SubscriptionFees.value($0,store:isolated)==22}
    SubscriptionFees.set(nil,for:g,store:isolated)
    check(previous==14.20 && shared && [g,ag].allSatisfy{SubscriptionFees.value($0,store:isolated)==nil},
          "shared overrides inherit an existing Antigravity fee and clear together only after explicit reset")
}
