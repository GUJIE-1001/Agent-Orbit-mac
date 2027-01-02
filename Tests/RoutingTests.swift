#if VERIFY
import AppKit

func routingTests(_ check:(Bool,String)->Void) {
    typealias Pick=RoutingAdvisor.Choice
    let now=Date(),later=now.addingTimeInterval(3600),soon=now.addingTimeInterval(60)
    let claude=ServiceCard.native(.claude),gemini=ServiceCard.native(.gemini),codex=ServiceCard.native(.openAI)
    let a=Pick(claude,updated:now,five:(89,soon),week:(65,later),now:now)!
    let b=Pick(gemini,updated:now,five:nil,week:(62,soon),now:now)!
    let c=Pick(codex,updated:now,five:(65,soon),week:nil,now:now)!
    check(a.period=="7d" && a.remaining==65 && a.reset==later && !b.quota.contains("5h"),
          "routing respects the tighter window and never invents five-hour limits")
    check(Pick(gemini,updated:now,five:(0,later),week:(90,later),now:now)==nil &&
          Pick(codex,updated:now,five:nil,week:nil,now:now)==nil &&
          Pick(claude,updated:now.addingTimeInterval(-901),five:(100,later),week:nil,now:now)==nil &&
          Pick(claude,updated:now,five:(100,now),week:nil,now:now)==nil,
          "no exhausted, stale, expired or unknown recommendations")
    let fallback=RoutingAdvisor.suggest([a,b,c],scores:[:],checked:nil,now:now)
    check(fallback?.0.card==codex && fallback?.1==nil,"quota-only ties favor the earlier reset")
    func row(_ org:String,_ score:Double,_ license:String="Proprietary")->RankingSnapshot.Entry {
        RankingSnapshot.Entry(name:"Sample",organization:org,license:license,rank:1,score:score,low:nil,high:nil,samples:nil)
    }
    let scores=RoutingAdvisor.leaders([row("Anthropic",100),row("Google DeepMind",120),row("Google",110),
                                       row("Anthropic",150,"Unreleased"),row("Unknown",200)])
    let match=RoutingAdvisor.suggest([a,b],scores:scores,checked:now,now:now)
    check(scores.count==2 && match?.0.card==gemini && match?.1==120,
          "known vendor scores break close quota ties without claiming model access")
    let stale=RoutingAdvisor.suggest([a,b],scores:scores,checked:now.addingTimeInterval(-3601),now:now)
    let depleted=Pick(gemini,updated:now,five:(15,later),week:(80,later),now:now)!
    check(stale?.0.card==claude && stale?.1==nil &&
          RoutingAdvisor.suggest([a,depleted],scores:scores,checked:now,now:now)?.0.card==claude,
          "expired ranking data and high scores cannot override significantly lower quota")
    let folder=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/.routing-"+UUID().uuidString)
    try! fm.createDirectory(at:folder,withIntermediateDirectories:true)
    defer {try? fm.removeItem(at:folder)}
    let store=RankingStore(folder:folder),advisor=RoutingAdvisor()
    let csv="""
    Display name,eci,eci_ci_low,eci_ci_high,date,Organization,Model accessibility,Accessibility group
    Demo A,120,110,130,2026-01-03,Google,API access,Closed weights
    Demo B,100,90,110,2026-01-03,Anthropic,API access,Closed weights
    """
    try! Data(csv.utf8).write(to:folder.appendingPathComponent(store.query.cacheKey))
    var changed=false
    advisor.load(store){changed=true}
    let end=Date().addingTimeInterval(2)
    while !changed && Date()<end {RunLoop.main.run(until:Date().addingTimeInterval(0.01))}
    check(changed && advisor.recommendation([a,b],now:Date())?.0.card==gemini &&
          !store.active && !store.loading && store.snapshot==nil && store.rows.isEmpty,
          "routing reads the local ECI fixture without activating the leaderboard or a refresh")
    advisor.reset()
    check(advisor.recommendation([a,b],now:Date())?.0.card==claude,"leaving Overview releases routing evidence")
}
#endif
