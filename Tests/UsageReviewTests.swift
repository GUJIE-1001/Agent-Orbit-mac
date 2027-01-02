import Foundation

func usageReviewTests(_ check:(Bool,String)->Void) {
    check(UsageFact.localPath("file:///work/Tools%20UI/../A/./")=="/work/A" &&
          UsageFact.localPath("file://remote/private")==nil && UsageFact.localPath("inferred")==nil,
          "only explicit local workspace paths, canonicalized without scanning")
    var book=TokenBook()
    let now=Date(),hour=Int(Calendar.current.dateInterval(of:.hour,for:now)!.start.timeIntervalSince1970)
    book.hours=[.openAI:[hour:150],.claude:[hour:30]]
    book.account=AccountTokens(["summary":["lifetimeTokens":900]])
    book.caches=[.openAI:[hour:CacheSample(hit:80,miss:20)]]
    let history:ProviderHistory=[.cursor:[hour:ProviderBucket(tokens:70)]]
    let ledger=ReviewLedger(book:book,providers:history,available:[.openAI,.claude],deepAPI:false,
                            range:ReviewLedger.period(.all))
    let a=UsageFact(service:.native(.openAI),date:now,tokens:120,path:"/dev/App",cache:CacheSample(hit:80,miss:10),interval:DateInterval(start:now,duration:20))
    let b=UsageFact(service:.native(.openAI),date:now,tokens:30,path:"/dev/App/",cache:CacheSample(hit:0,miss:10),interval:DateInterval(start:now.addingTimeInterval(10),duration:20))
    let c=UsageFact(service:.provider(.cursor),date:now,tokens:70,path:"/dev/App")
    let facts=ledger.reconcile([a,b,c])
    let projects=ProjectRow.group(facts)
    check(projects.count==2 && projects.first?.tokens==220 && projects.last?.path==nil && projects.last?.tokens==30,
          "project sums include unassigned local history and exclude duplicate profile totals")
    check(projects.first?.cache.rate==80 && projects.first?.active==30 && projects.last?.active==nil,
          "cache weights measured input, duration unions overlaps and preserves missing evidence")
    check(ProjectRow.details(facts,path:"/dev/App").map(\.tokens)==[150,70] &&
          ProjectRow.group(facts,selected:.native(.openAI)).first?.tokens==150,"project drill-down and service filter reconcile")
    var priced=UsageFact(service:.native(.openAI),date:now,tokens:1_200_000,cache:CacheSample(hit:400_000,miss:600_000),
                         model:"gpt-5.3-codex",input:1_000_000,output:200_000)
    var value=ModelPricing.Value(fee:2)
    value.add(priced)
    check(abs((value.multiple ?? 0)-8.4)<0.00001 && value.money=="$16.80","all 1.2M tokens at $14/M including every cached read")
    priced.model="gpt-5.3-codex-private"
    value.add(priced)
    check(value.fallbackTokens==priced.tokens && abs((value.multiple ?? 0)-32.4)<0.00001,"unknown model uses the named regular model and participates fully")
    priced.model="claude-sonnet-4-6";priced.cacheWrite=100_000
    check(abs((ModelPricing.estimate(priced) ?? 0)-18)<0.00001,"cache writes and reads use the same peak as output")
    priced.cache=nil
    check(ModelPricing.estimate(priced)==18 && SubscriptionFees.parse("0")==nil &&
          SubscriptionFees.parse("nan")==nil && SubscriptionFees.parse("10,50")==10.5,"absent split changes no price and fees are validated")
    let global=UsageFact(service:.provider(.cursor),date:now,tokens:1_000_000)
    check(ModelPricing.estimate(global)==2.5 && ModelPricing.fallback(.provider(.hermes))==10 && APIRates.maximum==180 &&
          ModelPricing.fallback(.provider(.deepseek))==1.2 && ModelPricing.fallback(.native(.gemini))==20 &&
          ModelPricing.Value().money=="—" && ModelPricing.money(0)=="$0.00","reference models preserve missing versus measured zero")
    let cards=Agent.allCases.map(ServiceCard.native)+ProviderID.allCases.map(ServiceCard.provider)
    check(cards.allSatisfy{APIRates.table[ModelPricing.reference($0)] != nil} &&
          ModelPricing.reference(.native(.openAI))=="gpt-6.3-astra" && ModelPricing.fallback(.native(.openAI))==40,
          "every fallback is an identified rate, never an implicit Pro tariff")
    check(ModelPricing.money(ModelPricing.fallback(.provider(.baidu)))=="$2.69" &&
          APIRates.canonical("baidu/ERNIE-5.1")=="ernie-5.1","Baidu regular price uses dated CNY reference")
    let pairs:[String?]=[nil,"unknown","gemini-4-carbon","google/gemini-2.5-flash","claude-sonnet-5-6"]
    check(pairs.allSatisfy{model in
        let gem=UsageFact(service:.native(.gemini),date:now,tokens:1_000_000,model:model)
        let gravity=UsageFact(service:.native(.antigravity),date:now,tokens:1_000_000,model:model)
        return ModelPricing.estimate(gem)==ModelPricing.estimate(gravity)
    },"Gemini and Antigravity share per-model prices and the same Google reference")
    check(APIRates.canonical("openai/gpt-5.4-2026-03-05")=="gpt-5.4" &&
          APIRates.canonical("claude-sonnet-4.6[1m]")=="claude-sonnet-4-6" &&
          APIRates.canonical("private/gpt-5.4")==nil && Set(APIRates.peaks.keys)==Set(APIRates.sources.keys) &&
          APIRates.table.values.allSatisfy{$0.peak>0 && APIRates.sources[$0.brand]?.hasPrefix("https://")==true},
          "known variants normalize to public IDs and all prices link to an official source")
    check(ModelPricing.compact(nil)==nil && ModelPricing.compact(0)=="$0.00" &&
          ModelPricing.compact(0.001)=="<$0.01" && ModelPricing.compact(1.25)=="$1.25" &&
          ModelPricing.compact(12_000)=="$12.0K" && ModelPricing.compact(25_000_000)=="$25.0M",
          "compact prices use currency and scale only, preserving absent and sub-cent values")
    var usage=TokenBook()
    usage.hours=[.openAI:[hour:1_200_000]]
    usage.apiHours=[.openAI:[hour:APITally(priced:1_000_000,dollars:14)]]
    let event=ProviderEvent(id:"fixture",date:now,total:1_000_000,model:"deepseek-v4-pro")
    let combined=ReviewLedger(book:usage,providers:[.deepseek:ProviderEvent.buckets([event,event])],available:[.openAI],
                              deepAPI:true,range:ReviewLedger.period(.today))
    let hud=combined.apiValues(),report=ModelPricing.values(combined.reconcile([]))
    check(hud[.native(.openAI)]?.money=="$22.00" && hud[.provider(.deepseek)]?.money=="$3.96" &&
          hud.mapValues(\.money)==report.mapValues(\.money),"mini panel and recap agree on residuals and duplicate provider events")
    let catalog=APIRates.table
    check(catalog["gpt-6.3-astra"]?.peak==40 && catalog["claude-opus-5-6"]?.peak==20 &&
          catalog["gemini-4-carbon"]?.peak==20 && catalog["gpt-5.5"]?.peak==30 &&
          catalog["seed-2-0-pro-260328"]?.peak==3 && catalog["qwen4-max"]?.peak==4.5,
          "catalog uses standard context with no long-context uplift")
    check(catalog["gpt-5.4-pro"]?.peak==180 && catalog["gpt-5.5-pro"]?.peak==180 &&
          catalog["gpt-5.4"]?.peak==15 && catalog["gemini-2.5-pro"]?.peak==10 &&
          catalog["claude-haiku-5-5"]?.peak==0.5 && catalog["grok-4.7"]?.peak==6,
          "Pro price only applies to the specific Pro models")
    print("API catalog",catalog.count,"models",APIRates.peaks.count,"brands")
    subscriptionPeriodTests(check)
    var older=c
    older.cache=CacheSample(hit:40,miss:20)
    let verified=ledger.reconcile([older]).first{$0.service==c.service}
    check(verified?.path==c.path && verified?.tokens==70 && verified?.cache==nil,
          "absent cache history never discards a verified path or invents a cache rate")
    let duplicate=ProjectRow.group(ledger.reconcile([a,a,c]))
    check(duplicate.reduce(0){$0+$1.tokens}==250 && duplicate.first?.path==nil,"overlapping evidence cannot inflate a ledger hour")
    let start=Date(timeIntervalSince1970:Double(hour)+1200)
    let rolling=ReviewLedger(book:book,providers:history,available:[.openAI,.claude],deepAPI:false,
                             range:DateInterval(start:start,duration:86400))
    let before=UsageFact(service:a.service,date:start.addingTimeInterval(-15),tokens:40)
    let after=UsageFact(service:a.service,date:start.addingTimeInterval(30),tokens:30,
                        interval:DateInterval(start:before.date,duration:45))
    let clipped=rolling.reconcile([before,after])
    check(clipped.count==1 && clipped.first?.tokens==30 && clipped.first?.interval?.duration==30,
          "rolling windows keep timed facts from a partial first hour without inventing a residual")

    var child=a,peer=b,third=c
    child.path="/dev/App/Sources";peer.path="file:///dev/App/Tests";third.projectRoot="/dev/App"
    let attributed=UsageFact.projects(ledger.reconcile([child,peer,third]))
    let grouped=ProjectRow.group(attributed)
    check(grouped.count==2 && grouped.first?.path=="/dev/App" && grouped.first?.tokens==220 &&
          grouped.first?.agents.count==2 && grouped.first?.cache.rate==80 && grouped.last?.path==nil &&
          grouped.reduce(0){$0+$1.tokens}==250 &&
          ProjectRow.details(attributed,path:"/dev/App",selected:.native(.openAI)).first?.tokens==150,
          "explicit workspace evidence joins clients before filtering while preserving order, unassigned and totals")
    func row(_ path:String,_ root:String?=nil)->UsageFact {
        UsageFact(service:a.service,date:now,tokens:1,path:path,projectRoot:root)
    }
    let independent=UsageFact.projects([
        row("/one/App","/one/App"),row("/two/App"),row("/one/Application"),row("/one/App/nested","/one/App/nested"),
        row("/one/App/nested/src"),row("/one/App/Sources"),row("/two/App/src"),
        row("/Users/test-unit/Documents/foo","/Users/test-unit/Documents"),
        row("/Users/test-unit/Documents/bar","/Users"),row("ssh://host/private","/one/App")])
    check(independent.map(\.path)==["/one/App","/two/App","/one/Application","/one/App/nested",
          "/one/App/nested","/one/App","/two/App/src","/Users/test-unit/Documents/foo",
          "/Users/test-unit/Documents/bar",nil],
          "use the deepest verified root, never a basename, sibling prefix, generic parent or remote location")
    let temporary=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/project-alias-"+UUID().uuidString)
    defer {try? fm.removeItem(at:temporary)}
    if temporary.path.hasPrefix(NSHomeDirectory()+"/"),NSHomeDirectory().hasPrefix("/Users/") {
        do {
            let target=temporary.appendingPathComponent("repo"),alias=temporary.appendingPathComponent("link")
            try fm.createDirectory(at:target.appendingPathComponent("sub"),withIntermediateDirectories:true)
            try fm.createSymbolicLink(atPath:alias.path,withDestinationPath:"repo")
            let linked=UsageFact.projects([row(target.path,target.path),row(alias.path),row(alias.path+"/sub")])
            check(Set(linked.compactMap(\.path))==[target.path] && linked.count==3,
                  "safe home directory aliases resolve a relative link both at the root and inside a child path")
        } catch {check(false,"Could not create isolated project alias fixture")}
    }
}

private func subscriptionPeriodTests(_ check:(Bool,String)->Void) {
    var cal=Calendar(identifier:.gregorian)
    cal.timeZone=TimeZone(identifier:"America/New_York")!
    func date(_ year:Int,_ month:Int,_ day:Int)->Date {
        cal.date(from:DateComponents(year:year,month:month,day:day))!
    }
    let today=date(2024,3,2),tomorrow=date(2024,3,3)
    let first=date(2024,11,3).addingTimeInterval(3600),second=first.addingTimeInterval(3600)
    var cached:DateInterval?
    let times=[first,first.addingTimeInterval(3599),second,second.addingTimeInterval(1),first]
    check(times.map{cal.reviewStart(.hour,for:$0,reusing:&cached)}==[first,first,second,second,first],
          "hour reuse distinguishes both local 1 AMs and out-of-order records at DST fallback")
    let week=SubscriptionPeriod.week.range(now:today,calendar:cal)
    let month=SubscriptionPeriod.month.range(now:today,calendar:cal)
    let year=SubscriptionPeriod.year.range(now:today,calendar:cal)
    let all=SubscriptionPeriod.all.range(now:today,calendar:cal)
    check(week.start==date(2024,2,26) && month.start==date(2024,3,1) && year.start==date(2024,1,1) &&
          all.start == .distantPast && [week,month,year,all].allSatisfy{$0.end==tomorrow},
          "subscription uses local Monday, month and year boundaries through today")
    let fee=SubscriptionPeriod.week.estimatedFee(monthly:31,range:week,months:[],calendar:cal)
    check(abs((fee ?? 0)-(4*31.0/29+2))<0.00001 &&
          SubscriptionPeriod.month.estimatedFee(monthly:31,range:month,months:[],calendar:cal)==31 &&
          SubscriptionPeriod.month.estimatedFee(monthly:nil,range:month,months:[],calendar:cal)==nil,
          "week prorates days across leap February and March, current month keeps the monthly price")
    let g=ServiceCard.native(.gemini),ag=ServiceCard.native(.antigravity)
    let rows=[UsageFact(service:g,date:today,tokens:1_000_000),
              UsageFact(service:ag,date:date(2024,3,1),tokens:1_000_000),
              UsageFact(service:ag,date:date(2024,1,1),tokens:1_000_000)]
    let values=ModelPricing.values(rows,countMonths:true,calendar:cal)
    let alias="openai/gpt-5.4-2026-03-05"
    let mixed=[UsageFact(service:g,date:today,tokens:1_000_000,model:alias),
               UsageFact(service:g,date:today,tokens:1_000_000,model:alias,api:APITally(priced:500_000,dollars:1)),
               UsageFact(service:ag,date:today,tokens:1_000_000,model:alias)]
    let priced=ModelPricing.values(mixed)
    check(priced[g]?.dollars==26 && priced[g]?.fallbackTokens==500_000 && priced[ag]?.dollars==15,
          "reused model names keep the per-row statement and per-service residual distinct")
    let combined=SubscriptionPeriod.year.comparison(for:g,values:values,monthly:20,range:year,combined:true)
    check(combined?.fee==40 && combined?.dollars==60 && combined?.delta=="+$20.00" &&
          SubscriptionPeriod.year.comparison(for:ag,values:values,monthly:20,range:year,combined:true)==nil &&
          SubscriptionPeriod.all.comparison(for:ag,values:values,monthly:20,range:all,combined:false)?.fee==40 &&
          values[g]?.dollars==20 && values[ag]?.dollars==40,
          "shared plans count each active month once, preserving separate values and filtered comparisons")
}
