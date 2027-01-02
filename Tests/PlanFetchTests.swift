import Foundation

enum PlanFetchTests {
    static func run() {
        let now = unix("2026-10-10T02:37:00Z")!
        let reset = "2026-10-10T12:00:00+08:00"
        let end = unix(reset)!
        let ms = end.timeIntervalSince1970 * 1000
        let key = "test-key.never-sent"
        accountFixtures(now,key)
        costFixtures(now)
        controlFixtures(now)
        func parse(_ id: ProviderID, _ raw: JSON) -> ProviderReading? {
            // JSON round-trip to exercise NSNumber vs boolean bridging.
            let bytes = try! JSONSerialization.data(withJSONObject:raw)
            return try? PlanFetch.parse(id,dict(bytes)!,now:now)
        }

        for (endpoint,host,bearer) in [(PlanEndpoint.kimi,"api.kimi.com",true),
                                      (.minimax,"api.minimax.cn",true),(.glm,"open.bigmodel.cn",false),
                                      (.glmStats(now,end),"open.bigmodel.cn",false),(.glmDetail(now),"open.bigmodel.cn",false),
                                      (.deepSeekBalance,"api.deepseek.com",true)] {
            let req = try! endpoint.request(key:key)
            precondition(req.url?.scheme == "https" && req.url?.host == host && req.httpMethod == "GET")
            precondition(!req.url!.absoluteString.contains(key) && !req.httpShouldHandleCookies)
            precondition(req.value(forHTTPHeaderField:"Authorization") == (bearer ? "Bearer " : "") + key)
            precondition((try? endpoint.request(key:"a\r\nX-Test: bad")) == nil)
        }

        let grok: JSON = ["status":"ok","partialFailure":NSNull(),"period":"weekly","usedPercent":26.4,"resetsAt":reset]
        precondition(parse(.grok,grok)?.windows == [.init(minutes:10080,usedPercent:26.4,reset:end)])
        for bad in [true,101,-1,"NaN",NSNull()] as [Any] {
            var raw = grok
            raw["usedPercent"] = bad
            precondition(parse(.grok,raw) == nil)
        }
        precondition(parse(.grok,["status":"ok","usedPercent":5,"partialFailure":"timeout"]) == nil)
        precondition(parse(.grok,["status":"ok","usedPercent":5,"resetsAt":now.timeIntervalSince1970-1]) == nil)
        precondition(parse(.grok,["status":"modelEndpoint","usedPercent":0]) == nil)
        let period:JSON=["period_type":"WEEKLY","end":reset]
        let credits:JSON=["credit_usage_percent":"12.5","current_period":period]
        precondition(parse(.grok,credits)?.windows == [.init(minutes:10080,usedPercent:12.5,reset:end)])
        let monthly:JSON=["monthlyLimit":"120","usage":["includedUsed":"30"],"billingCycle":["billingPeriodEnd":ms]]
        precondition(parse(.grok,["config":monthly])?.windows == [.init(minutes:43200,usedPercent:25,reset:end)])
        let week:JSON=["monthlyLimit":50,"used":20,"billingPeriodStart":ms-7*86400000,"billingPeriodEnd":ms]
        precondition(parse(.grok,week)?.windows == [.init(minutes:10080,usedPercent:40,reset:end)])
        precondition(parse(.grok,["monthlyLimit":0,"totalUsed":0])==nil)
        let response:JSON = ["config":["creditUsagePercent":41.5,
                                       "currentPeriod":["type":"USAGE_PERIOD_TYPE_WEEKLY","end":reset]]]
        let alt = try! PlanFetch.load(.grok,key:nil,now:now,get:{ _,_ in preconditionFailure() },cli:{ name,args in
            precondition(name == "grok")
            if args == ["usage","--json"] { throw ProviderFailure.unavailable }
            precondition(args == ["agent","stdio"])
            return response
        })
        precondition(alt.windows == [.init(minutes:10080,usedPercent:41.5,reset:end)])
        var rpc = PlanBilling()
        let pipe = Pipe()
        try! PlanBilling.start(pipe.fileHandleForWriting)
        var bytes = Data(#"{"jsonrpc":"2.0","id":1,"result":{}}"#.utf8)
        let incomplete = try! rpc.read(&bytes,pipe.fileHandleForWriting)
        precondition(incomplete == nil)
        bytes.append(10)
        bytes.append(try! JSONSerialization.data(withJSONObject:["jsonrpc":"2.0","id":2,"result":response]))
        bytes.append(10)
        let answer = try! rpc.read(&bytes,pipe.fileHandleForWriting)
        precondition(answer?["config"] != nil && bytes.isEmpty)
        try! pipe.fileHandleForWriting.close()
        let sent = pipe.fileHandleForReading.readDataToEndOfFile()
        precondition(sent.split(separator:10).compactMap{dict($0)?["method"] as? String} == ["initialize","_x.ai/billing"])

        let kimi: JSON = ["usages":["limit_5h":["used_ratio":0.2,"reset_time":reset],
                                   "limit_month_total":["used_ratio":"0.75"],
                                   "limit_month_code":["used_ratio":0.1]]]
        precondition(parse(.kimi,kimi)?.windows == [.init(minutes:300,usedPercent:20,reset:end),
                                                    .init(minutes:43200,usedPercent:75)])
        var legacy = kimi
        legacy["limits"] = [["window":["duration":5,"timeUnit":"TIME_UNIT_HOUR"],
                              "detail":["limit":"1000","remaining":"740","resetTime":reset]]]
        precondition(parse(.kimi,legacy)?.windows.first?.used == 260)
        precondition(parse(.kimi,["usages":["limit_month_code":["used_ratio":0.5]]]) == nil)
        let intervals:[JSON]=[
            ["time_window":["window_duration":300,"time_unit":"TIME_UNIT_MINUTE","reset_time":ms],
             "detail":["used_value":30,"limit_value":100]],
            ["period":["duration":1,"unit":"week"],"detail":["used_percent":20]]]
        let wrapped:JSON=["usage":["remaining":250,"limit":1000,"reset_at":reset],"rate_limits":intervals,
                          "usages":["limit_5h":["used_ratio":0.4],"limit_7d":["used_ratio":0.8]]]
        precondition(parse(.kimi,["data":wrapped])?.windows == [
            .init(minutes:300,usedPercent:30,reset:end,used:30,total:100,unit:"requests"),
            .init(minutes:10080,usedPercent:75,reset:end,used:750,total:1000,unit:"requests")])
        precondition(parse(.kimi,["limits":intervals])?.windows.last == .init(minutes:10080,usedPercent:20))
        precondition(parse(.kimi,["usage":["limit":200,"remaining":400]])==nil)
        precondition(parse(.kimi,["usage":["percentage":"75%","resetAt":1]])==nil)

        let mm:JSON = ["model_remains":[["model_name":"general","current_interval_status":3,
                                         "current_interval_used_percent":"0%","current_weekly_used_percent":"8%",
                                         "weekly_end_time":ms]]]
        precondition(parse(.minimax,mm)?.windows == [.init(minutes:10080,usedPercent:8,reset:end)])
        precondition(parse(.minimax,["model_remains":[["current_interval_remaining_percent":85]]])?.windows.first?.usedPercent == 15)
        precondition(parse(.minimax,["model_remains":[["current_interval_usage_count":54]]]) == nil)
        var failed = mm
        failed["base_resp"] = ["status_code":1016]
        precondition(parse(.minimax,failed) == nil)
        let multi:JSON=["data":["model_remains":[
            ["model_name":"video","current_interval_used_percent":95],
            ["model_name":"general","current_interval_used_percent":"15% ","current_interval_total_percent":"60%",
             "current_weekly_status":3,"current_weekly_remaining_percent":"0%","weekly_end_time":ms]]]]
        precondition(parse(.minimax,multi)?.windows == [
            .init(minutes:300,usedPercent:25),.init(minutes:10080,usedPercent:100,reset:end)])
        precondition(parse(.minimax,["model_remains":[["model_name":"video","current_interval_remaining_percent":70]]])==nil)

        let glm:JSON = ["code":200,"success":true,"data":["limits":[
            ["type":"TIME_LIMIT","unit":5,"number":1,"percentage":99],
            ["type":"CREDIT_LIMIT","unit":6,"number":1,"percentage":55],
            ["type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":12,"nextResetTime":ms]]]]
        let usage:JSON = ["code":200,"success":true,"data":["x_time":["2026-10-10 09:00","2026-10-10 10:00"],
                                                           "modelDataList":[["modelName":"glm-5","tokensUsage":[104,205]]]]]
        let result = try! PlanFetch.load(.glm,key:key,now:now,get:{ endpoint,given in
            precondition(given == key)
            switch endpoint {
            case .glm: return glm
            case .glmDetail: throw ProviderFailure.unavailable
            case .glmStats(let from,let to):
                precondition(from == unix("2026-10-08T16:00:00Z") && to == unix("2026-10-10T02:59:59Z"))
                return usage
            default: preconditionFailure()
            }
        },cli:{ _,_ in preconditionFailure() })
        precondition(result.windows == [.init(minutes:300,usedPercent:12,reset:end),.init(minutes:10080,usedPercent:55),
                                        .init(minutes:43200,usedPercent:99,unit:"MCP")])
        let alternateGLM:JSON=["data":["limits":[
            ["limit_type":"tokens_limit","unit":3,"number":5,"usage":100,"remaining":60,"next_reset_time":ms],
            ["type":"CREDIT_LIMIT","unit":6,"number":1,"usage":200,"remaining":150,"current_value":45],
            ["type":"TIME_LIMIT","unit":5,"number":1,"usage":80,"remaining":70,"nextResetTime":reset]]]]
        let decodedGLM=parse(.glm,alternateGLM)
        precondition(decodedGLM?.windows == [
            .init(minutes:300,usedPercent:40,reset:end),
            .init(minutes:10080,usedPercent:25,used:50,total:200,unit:"Credits"),
            .init(minutes:43200,usedPercent:12.5,reset:end,used:10,total:80,unit:"MCP")])
        precondition(decodedGLM?.events.isEmpty==true)
        precondition(parse(.glm,alternateGLM.merging(["success":false]){$1})==nil)
        precondition(result.events.map(\.total) == [104,205] && result.events.first?.date == unix("2026-10-10T01:00:00Z"))
        let partial = try! PlanFetch.load(.glm,key:key,now:now,get:{ endpoint,_ in
            if case .glm = endpoint {return glm}
            throw ProviderFailure.network
        },cli:{ _,_ in preconditionFailure() })
        precondition(partial.windows == result.windows && partial.events.isEmpty)
        let detailed = try! PlanFetch.load(.glm,key:key,now:now,get:{ endpoint,given in
            precondition(given == key)
            if case .glm = endpoint {return glm}
            guard case .glmDetail(let day) = endpoint else {preconditionFailure()}
            let breakdown: [JSON] = [
                ["modelCode":"cached_input","tokensUsage":[90]],
                ["modelCode":"uncached_input","tokensUsage":[10]],
                ["modelCode":"output","tokensUsage":[8]]]
            let single: JSON = ["modelName":"glm-5","totalTokensUsage":[108],
                                "cachedInputTokensUsage":[90],"uncachedInputTokensUsage":[10],"outputTokensUsage":[8]]
            let rows = now.timeIntervalSince(day) < 86400 ? breakdown+[single]:breakdown
            return ["success":true,"code":200,"data":["modelUsage":["xTime":["10:00:00"],"modelDataList":rows]]]
        },cli:{ _,_ in preconditionFailure() })
        precondition(detailed.events.count == 2)
        precondition(detailed.events.allSatisfy{ $0.hit == 90 && $0.miss == 10 && $0.input == 100 && $0.total == 108 })
        precondition(detailed.events.first?.date == unix("2026-10-10T02:00:00Z"))
        // A separate hourly breakdown can fill in missing cache fields only
        // when it describes exactly the same total as the model rows.
        let combined = try! PlanFetch.load(.glm,key:key,now:now,get:{ endpoint,_ in
            if case .glm = endpoint {return glm}
            guard case .glmDetail(let day) = endpoint else {preconditionFailure()}
            let rows:[JSON] = [
                ["modelName":"glm-5","totalTokensUsage":[60]],
                ["modelName":"glm-4","totalTokensUsage":[48]],
                ["modelCode":"cached_input","tokensUsage":[90]],
                ["modelCode":"uncached_input","tokensUsage":[10]],
                ["modelCode":"output","tokensUsage":[now.timeIntervalSince(day)<86400 ? 8:9]]]
            return ["success":true,"code":200,"data":["modelUsage":["x_time":["10:00"],"modelDataList":rows]]]
        },cli:{ _,_ in preconditionFailure() })
        precondition(combined.events.count==3 && combined.events.reduce(0,{$0+$1.total})==216)
        precondition(combined.events.first?.hit==90 && combined.events.first?.miss==10)
        precondition(combined.events.dropFirst().allSatisfy{$0.hit==nil && $0.miss==nil})

        let tokenPlan = parse(.qwen,["per1MonthPercentage":0.125,"per1MonthResetTime":ms])
        precondition(tokenPlan?.windows == [.init(minutes:43200,usedPercent:12.5,reset:end)])
        let qwen = try! PlanFetch.load(.qwen,key:nil,now:now,get:{ _,_ in preconditionFailure() },cli:{ cmd,args in
            precondition(cmd == "bl")
            if args[1] == "token-plan" {return ["hasQuotaData":false]}
            precondition(args[1] == "coding-plan")
            return ["per5Hour":["usedQuota":1,"totalQuota":4,"resetTime":ms]]
        })
        precondition(qwen.windows == [.init(minutes:300,usedPercent:25,reset:end,used:1,total:4,unit:"requests")])
        let empty:JSON=["hasQuotaData":false,"per1MonthPercentage":0]
        precondition(parse(.qwen,empty)==nil)
        let fallback=try! PlanFetch.load(.qwen,key:nil,now:now,get:{_,_ in preconditionFailure()},cli:{name,args in
            precondition(name=="bl")
            if args[0]=="usage" {return empty}
            precondition(args[0]=="console" && args[1]=="call" && args.contains("domestic"))
            return ["Success":true,"Data":["per1MonthPercentage":0.125,"per1MonthResetTime":ms]]
        })
        precondition(fallback.windows==tokenPlan?.windows)
        precondition(parse(.qwen,["Success":false,"Data":["per1MonthPercentage":0.125]])==nil)

        let ark:JSON = ["items":[["product":"coding-plan","subscribed":true,
                                  "periods":[["label":"weekly","percent":30]]],
                                 ["product":"agent-plan","subscribed":true,
                                  "periods":[["label":"5h","used":20,"total":80,"reset_at":reset]]]]]
        let doubao = try! PlanFetch.load(.doubao,key:nil,now:now,get:{ _,_ in preconditionFailure() },cli:{ name,args in
            precondition(name == "arkcli" && args.suffix(2)==["--format","json"])
            if args[1]=="plan" {return ark}
            let t = now.timeIntervalSince1970 * 1000
            return ["details":[["time":t,"unit":"Tokens","usage":300,"billing_type":"WithinPlan"],
                               ["time":t,"unit":"Tokens","usage":70,"billing_type":"OutsideOfPlan"],
                               ["time":t,"unit":"Images","usage":5,"billing_type":"WithinPlan"]]]
        })
        precondition(doubao.windows == [.init(minutes:300,usedPercent:25,reset:end,used:20,total:80,unit:"AFP")])
        precondition(doubao.events.map(\.total) == [300,70] && Set(doubao.events.map(\.id)).count == 2)
        let errorBucket:JSON=["items":[["product":"agent-plan","subscribed":true,"error":"denied","periods":[["label":"5h","percent":55]]],
            ["product":"coding-plan","subscribed":true,"periods":[["label":"session","percent":15],["label":"5h","percent":15]]]]]
        precondition(parse(.doubao,errorBucket)?.windows == [.init(minutes:300,usedPercent:15)])
        let resetBucket:JSON=["items":[["product":"agent-plan","subscribed":true,
            "periods":[["label":"5h","total":100,"percent":0,"reset_at":ms]]]]]
        precondition(parse(.doubao,resetBucket)?.windows == [.init(minutes:300,usedPercent:0,reset:end,used:0,total:100,unit:"AFP")])

        var tc:JSON = ["PackageStatus":"active","TotalCredits":"500","TotalUsed":"25","CycleCredits":"500",
                       "PeriodEndDate":reset,"InputToken":100,"CacheToken":40,"OutputToken":20]
        let summary = parse(.tencent,["Response":tc])
        precondition(summary?.windows.first?.usedPercent == 5 && summary?.windows.first?.reset == end)
        precondition(summary?.aggregate == nil)
        tc["CacheToken"]=120
        precondition(parse(.tencent,["Response":tc])?.aggregate==nil)
        tc["CacheToken"]=40
        tc["TotalToken"] = 120
        precondition(parse(.tencent,["Response":tc])?.aggregate?.miss == 60)
        tc["TotalToken"] = 160
        precondition(parse(.tencent,["Response":tc])?.aggregate?.miss == 100)
        tc["CycleCredits"] = "50"
        precondition(parse(.tencent,["Response":tc])?.windows.first?.reset == nil)
        tc["PackageStatus"] = "unpurchased"
        precondition(parse(.tencent,["Response":tc]) == nil)

        for id in ProviderID.allCases {precondition(parse(id,[:]) == nil)}
        for id in [ProviderID.kimi,.glm] {
            do {
                _ = try PlanFetch.load(id,key:nil,now:now,get:{ _,_ in preconditionFailure() },cli:{ _,_ in preconditionFailure() })
                preconditionFailure()
            } catch ProviderFailure.missingKey {} catch {preconditionFailure()}
        }
        print("Plan quota windows and usage fixtures passed")
    }
}

private extension PlanFetchTests {
    static func accountFixtures(_ now:Date,_ key:String) {
        let local=PlanCredential(lane:.china,key:key)
        let abroad=PlanCredential(lane:.global,key:key)
        let moon=PlanCredential(lane:.moonshotCN,key:key)
        precondition((try? PlanCredential.decode(moon.encode()!,id:.kimi))?.lane == .moonshotCN)
        precondition((try? PlanCredential.decode(moon.encode()!,id:.minimax))==nil)
        let original=try! PlanCredential.decode(Data(key.utf8),id:.minimax)
        precondition(original.lane == .original)
        precondition(abroad.scope != local.scope && !abroad.scope.contains(key))
        for (endpoint,host) in [(PlanEndpoint.kimiGlobal,"api.kimi.ai"),
            (.moonshot(false),"api.moonshot.cn"),(.moonshot(true),"api.moonshot.ai"),
            (.glmWallet(false),"open.bigmodel.cn"),(.glmWallet(true),"api.z.ai"),(.glmGlobal,"api.z.ai"),
            (.miniWallet(false),"api.minimaxi.com"),(.miniPlan(true),"api.minimax.io"),
            (.miniLegacy(false),"api.minimaxi.com"),(.miniSpend(true,now),"api.minimax.io"),
            (.workBuddy(false,now),"copilot.tencent.com"),(.workBuddy(true,now),"www.workbuddy.ai")] {
            let req=try! endpoint.request(key:key)
            precondition(req.url?.scheme=="https" && req.url?.host==host && !req.httpShouldHandleCookies)
            precondition(req.value(forHTTPHeaderField:"Authorization")=="Bearer "+key && !req.url!.absoluteString.contains(key))
            precondition((try? endpoint.request(key:"a\nInjected: no"))==nil)
            if case .workBuddy=endpoint {
                precondition(req.httpMethod=="POST" && dict(req.httpBody!)?["Status"] as? [Int]==[0,3])
            } else {precondition(req.httpMethod=="GET")}
        }
        let noCLI:(String,[String])throws->JSON={_,_ in preconditionFailure()}
        let mini=try! PlanAccount.load(.minimax,abroad,now:now,get:{ endpoint,given in
            precondition(given==key)
            switch endpoint {
            case .miniPlan(true):return ["model_remains":[["current_interval_remaining_percent":72]]]
            case .miniWallet(true):return ["base_resp":["status_code":0],"available_amount":"8.50","cash_balance":6.2]
            case .miniSpend(true,_):return ["base_resp":["status_code":0],"consume_cash_sum":"0.123","recharge_sum":500]
            default:preconditionFailure()
            }
        },cli:noCLI)
        precondition(mini.windows.first?.usedPercent==28 && mini.billedToday==0.123 && mini.money(mini.balance)=="$8.50")
        let onlyQuota=try! PlanAccount.load(.minimax,original,now:now,get:{ endpoint,_ in
            if case .minimax=endpoint {return ["model_remains":[["current_interval_remaining_percent":48]]]}
            preconditionFailure()
        },cli:noCLI)
        precondition(onlyQuota.windows.first?.usedPercent==52 && onlyQuota.balance==nil)
        let glm=try! PlanAccount.load(.glm,local,now:now,get:{ endpoint,_ in
            if case .glmWallet(false)=endpoint {return ["code":200,"data":["availableBalance":"0E-9","totalSpendAmount":"1.246"]]}
            throw ProviderFailure.unavailable
        },cli:noCLI)
        precondition(glm.money(glm.balance)=="¥0.00" && glm.billedTotal==1.246 && glm.windows.isEmpty)
        let moonshot=try! PlanAccount.load(.kimi,moon,now:now,get:{ endpoint,_ in
            guard case .moonshot(false)=endpoint else {preconditionFailure()}
            return ["data":["available_balance":54.33,"cash_balance":4.33,"voucher_balance":50]]
        },cli:noCLI)
        precondition(moonshot.money(moonshot.balance)=="¥54.33")
        let packages:[JSON]=[
            ["Status":0,"CycleCapacitySizePrecise":50,"CycleCapacityRemainPrecise":"36.5"],
            ["Status":3,"CycleCapacitySizePrecise":50,"PackageEndTime":"2026-10-10 11:00:00"],
            ["Status":3,"CycleCapacitySizePrecise":50,"PackageEndTime":"2026-10-10 10:35:00"],["Status":1]]
        let wb=try! PlanAccount.workBuddy(["data":["Accounts":packages]],now:now)
        precondition(wb.balance==nil && wb.windows==[ProviderWindow(minutes:0,usedPercent:63.5,used:63.5,total:100,unit:"Credits")])
        let wbStandalone=try! PlanAccount.load(.workbuddy,local,now:now,get:{ endpoint,_ in
            guard case .workBuddy(false,_)=endpoint else {preconditionFailure()}
            return ["data":["Accounts":packages]]
        },cli:noCLI)
        precondition(wbStandalone.plan=="WorkBuddy" && wbStandalone.windows==wb.windows)
        precondition((try? PlanAccount.workBuddy(["Accounts":packages+[["Status":0]]],now:now))==nil)
        precondition((try? PlanAccount.workBuddy(["Accounts":packages,"TotalCount":111],now:now))==nil)
        precondition((try? PlanAccount.workBuddy(["Accounts":[]],now:now))==nil)
        print("PASS regional key routing, optional MiniMax and GLM reports, Moonshot wallet, WorkBuddy credits")
    }

    static func costFixtures(_ now:Date) {
        func sample(_ old:PlanSpend?,_ amount:Double,_ seconds:Double,_ scope:String="scope",_ currency:String="CNY",
                    billed:Double?=nil,total:Double?=nil)->PlanSpend {
            let snapshot=ProviderReading(balance:amount,currency:currency,date:now.addingTimeInterval(seconds),
                                         billedToday:billed,billedTotal:total)
            return PlanSpend.observed(snapshot,scope:scope,previous:old)!
        }
        let base=sample(nil,100,0)
        precondition(base.amount==nil)
        let drop=sample(base,97,5)
        precondition(drop.amount==3 && drop.display(now:now.addingTimeInterval(6))=="¥3.00")
        precondition(sample(drop,97,10).amount==3 && sample(drop,87,1)==drop)
        let topup=sample(drop,195,11)
        precondition(topup.amount==3 && sample(topup,194,12).amount==4)
        precondition(sample(drop,1,6,"different").amount==nil && sample(drop,1,6,"scope","USD").amount==nil)
        precondition(sample(drop,1,86400).amount==nil && drop.display(now:now.addingTimeInterval(86400))==nil)
        let accurate=sample(drop,1,6,billed:0.31)
        precondition(sample(accurate,1,7,billed:0.31).amount==0.31)
        let prior=sample(nil,11,0,total:30)
        precondition(sample(prior,20,1,total:32).amount==2)
        print("PASS daily costs, same-key snapshots, replacement reports, recharge, currency and date boundaries")
    }
    static func controlFixtures(_ now:Date) {
        var parser=PlanControl()
        for text in ["Context 50% left","5 hours 25%","每周已用 101%","余额 999","今日余额 ¥220","每周已用 30% 剩余","每周限额 5% 其它文字"] {
            parser.add(text,now:now)
        }
        precondition(parser.reading(now:now)==nil)
        parser.add("5 小时额度剩余 66% · 1小时30分钟后重置",now:now)
        parser.add("Weekly limit 70.5% used · resets in 2d 3h",now:now)
        parser.add("API 余额：¥23.02",now:now)
        let captured=parser.reading(now:now)!
        precondition(captured.windows.map(\.usedPercent)==[34,70.5] && captured.balance==23.02)
        precondition(captured.windows.first?.reset==now.addingTimeInterval(5400))
        precondition(captured.windows.last?.reset==now.addingTimeInterval(51*3600))
        parser.add("每周剩余 60%",now:now)
        precondition(parser.reading(now:now)==nil)
        print("PASS explicit visible quota controls only, optional countdown and currency, conflicting account rejection")
    }
}
