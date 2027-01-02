import Foundation

// Run on a utility queue. The transport is injectable so tests need neither
// accounts nor installed clients. The only credentials accepted here are
// explicit Kimi Code, MiniMax subscription and BigModel China keys.
enum PlanFetch {
    static func fetch(_ id: ProviderID, key: String?) throws -> ProviderReading {
        try load(id, key:key, now:Date(), get:PlanTransport.get, cli:PlanTransport.cli)
    }

    static func load(_ id: ProviderID, key: String?, now: Date,
                     get: (PlanEndpoint, String) throws -> JSON,
                     cli: (String,[String]) throws -> JSON) throws -> ProviderReading {
        let key = key?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        switch id {
        case .grok:
            do {
                let raw = try cli("grok",["usage","--json"])
                return try parse(id,raw,now:now)
            } catch ProviderFailure.missingCLI { throw ProviderFailure.missingCLI }
            catch {
                return try parse(id,cli("grok",["agent","stdio"]),now:now)
            }
        case .kimi:
            guard !key.isEmpty else { throw ProviderFailure.missingKey }
            return try parse(id, get(.kimi,key), now:now)
        case .minimax:
            let data = try key.isEmpty ? cli("mmx",["quota","show","--output","json"]) : get(.minimax,key)
            return try parse(id, data, now:now)
        case .glm:
            guard !key.isEmpty else { throw ProviderFailure.missingKey }
            var result = try parse(id, get(.glm,key), now:now)
            // BigModel groups longer ranges into days. Request yesterday
            // and today to preserve hourly granularity and stable bucket IDs.
            let cal = PlanTransport.chinaCalendar
            let today = cal.startOfDay(for:now)
            let from = today.addingTimeInterval(-86400)
            // The newer endpoint includes cached and uncached input token
            // counts, but returns hourly buckets only for one day at a time.
            if let data = try? get(.glmDetail(today),key),
               let current = glmDetail(data,day:today,now:now) {
                result.events = current
                if let other = try? get(.glmDetail(from),key),
                   let previous = glmDetail(other,day:from,now:now) {
                    result.events += previous
                    if !result.events.isEmpty { return result }
                }
            }
            let to = (cal.dateInterval(of:.hour, for:now)?.end ?? now).addingTimeInterval(-1)
            if let stats = try? get(.glmStats(from,to),key) {
                // Do not add a second report for the same day.
                let currentDays = Set(result.events.map{cal.startOfDay(for:$0.date)})
                result.events += glmStats(stats, now:now).filter{!currentDays.contains(cal.startOfDay(for:$0.date))}
            }
            return result
        case .qwen:
            // These are independent plans. Never combine their windows.
            for product in ["token-plan","coding-plan"] {
                do {
                    let usage = try cli("bl",["usage",product,"--output","json"])
                    return try parse(id,usage,now:now)
                } catch ProviderFailure.missingCLI { throw ProviderFailure.missingCLI }
                catch ProviderFailure.unauthorized { throw ProviderFailure.unauthorized }
                catch { continue }
            }
            // Older Bailian releases can query Personal quota with the
            // existing domestic CLI login. No browser cookie or team roster.
            let args = ["console","call","--api","zeldaHttp.apikeyMgr./tokenplan/personal/api/v2/usage",
                        "--data","{}","--console-region","cn-beijing","--console-site","domestic","--output","json"]
            return try parse(id,cli("bl",args),now:now)
        case .doubao:
            var result = try parse(id,cli("arkcli",["usage","plan","--format","json"]),now:now)
            if result.plan == "Agent Plan" {
                let date = PlanTransport.chinaTime("yyyy-MM-dd")
                let args = ["usage","plan-details","--start",date.string(from:now.addingTimeInterval(-6*86400)),
                            "--end",date.string(from:now),"--interval","Hour","--format","json"]
                if let stats = try? cli("arkcli",args) { result.events = arkStats(stats,now:now) }
            }
            return result
        case .tencent:
            let args = ["tokenhub","DescribeTokenPlanPersonalPackage","--ProductType","personal","--output","json"]
            let raw = try cli("tccli",args)
            if (raw["Response"] as? JSON)?["PackageStatus"] as? String == "unpurchased" {
                var hy = args
                hy[3] = "personal-hunyuan"
                return try parse(id,cli("tccli",hy),now:now)
            }
            return try parse(id,raw,now:now)
        case .deepseek,.baidu,.hermes,.openclaw,.opencode,.cursor,.copilot,.workbuddy:
            // Separate DeepSeek / WorkBuddy API adapters, opt-in Baidu page reader, and local-only tools.
            throw ProviderFailure.unsupported
        }
    }

    private static func number(_ value: Any?) -> Double? {
        let n: Double?
        if let v = value as? NSNumber, CFGetTypeID(v) != CFBooleanGetTypeID() {
            n = v.doubleValue
        } else if let s = value as? String, s.utf8.count <= 40 {
            n = Double(s.trimmingCharacters(in:.whitespacesAndNewlines))
        } else { return nil }
        guard let n, (0...1e15).contains(n) else { return nil }
        return n
    }

    private static func percent(_ value: Any?) -> Double? {
        if let s = (value as? String)?.trimmingCharacters(in:.whitespacesAndNewlines), s.hasSuffix("%") {
            return number(String(s.dropLast()))
        }
        return number(value)
    }

    private static func field(_ row: JSON, _ names: String...) -> Any? {
        for name in names {
            if let value = row[name], !(value is NSNull) { return value }
        }
        return nil
    }

    private static func timestamp(_ value: Any?) -> Date? {
        if let n = number(value) { return unix(n) }
        guard let s = value as? String, s.utf8.count <= 48 else { return nil }
        return unix(s)
    }

    private static func window(_ minutes: Int, _ pct: Double?, _ reset: Any?, now: Date,
                               used: Double? = nil, total: Double? = nil, unit: String? = nil) -> ProviderWindow? {
        var percentage = pct
        let counts = used != nil && (total ?? 0) > 0
        if let used, let total, counts { percentage = 100 * (used / total) }
        guard let percentage, (0...100).contains(percentage) else { return nil }
        var end = timestamp(reset)
        if let date = end {
            guard date > now else { return nil }
            let maxHours = minutes == 43200 || minutes == 0 ? 32 * 24 : minutes / 60
            if date.timeIntervalSince(now) > Double(maxHours * 3600 + 300) { end = nil }
        }
        return ProviderWindow(minutes:minutes, usedPercent:percentage, reset:end,
                              used:counts ? used:nil, total:counts ? total:nil, unit:counts || unit=="MCP" ? unit:nil)
    }

    static func parse(_ id: ProviderID, _ raw: JSON, now: Date) throws -> ProviderReading {
        var result = ProviderReading(date:now)
        switch id {
        case .grok:
            result.plan = "Grok"
            guard field(raw,"partialFailure","partial_failure") == nil,
                  raw["status"] == nil || raw["status"] as? String == "ok" else { throw ProviderFailure.unavailable }
            if let w = grok(raw,now:now) {result.windows = [w]}
        case .kimi:
            result.plan = "Kimi Code"
            result.windows = kimi(raw,now:now)
        case .minimax:
            let body = raw["data"] as? JSON ?? raw
            for response in [raw["base_resp"],body["base_resp"]] {
                if let status = number((response as? JSON)?["status_code"]), status != 0 {
                    throw status == 1016 || status == 1003 ? ProviderFailure.unauthorized : ProviderFailure.unavailable
                }
            }
            result.plan = "M Plan"
            result.windows = minimax(body["model_remains"] != nil ? body:raw,now:now)
        case .glm:
            if [401,403].contains(number(raw["code"]) ?? 0) { throw ProviderFailure.unauthorized }
            guard raw["success"] == nil || raw["success"] as? Bool == true,
                  raw["code"] == nil || number(raw["code"]) == 200,
                  let data = raw["data"] as? JSON, let limits = data["limits"] as? [JSON]
            else { throw ProviderFailure.unavailable }
            result.plan = "Coding Plan"
            for row in limits {
                let type = (field(row,"type","limit_type") as? String)?.uppercased()
                let reset = field(row,"nextResetTime","next_reset_time")
                let percentage = percent(field(row,"percentage","usedPercent","used_percent"))
                let total = number(row["usage"])
                var used = number(field(row,"currentValue","current_value"))
                if let total,let left = number(row["remaining"]),left<=total {
                    used = max(used ?? 0,total-left)
                }
                // TIME_LIMIT uses a nominal one-minute unit. It is the
                // separate monthly MCP tool pool, never model tokens.
                if type == "TIME_LIMIT" {
                    if let w = window(43200,percentage,reset,now:now,used:used,total:total,unit:"MCP") {
                        result.windows.append(w)
                    }
                    continue
                }
                guard type == "TOKENS_LIMIT" || type == "CREDIT_LIMIT",
                      let unit = number(row["unit"]), unit.rounded()==unit, let count = number(row["number"]),
                      let scale = [1:1440,3:60,5:1,6:10080][Int(unit)],
                      count > 0, count <= 43200, count.rounded() == count else { continue }
                let duration = Int(count) * scale
                guard [300,1440,10080,43200].contains(duration) else { continue }
                // The API's TOKENS_LIMIT percentage is a subscription quota,
                // never the number of input or output tokens.
                if var w = window(duration,percentage,reset,now:now,used:used,total:total,unit:"Credits") {
                    if type == "TOKENS_LIMIT" {w.used=nil;w.total=nil;w.unit=nil}
                    result.windows.append(w)
                }
            }
        case .qwen:
            let data = try bailian(raw)
            if data["per5Hour"] != nil || data["perWeek"] != nil || data["perBillMonth"] != nil {
                result.plan = "Coding Plan"
                for (field,minutes) in [("per5Hour",300),("perWeek",10080),("perBillMonth",43200)] {
                    guard let row = data[field] as? JSON else { continue }
                    if let w = window(minutes,number(row["percentage"]).map{$0*100},row["resetTime"],now:now,
                                      used:number(row["usedQuota"]),total:number(row["totalQuota"]),unit:"requests") {
                        result.windows.append(w)
                    }
                }
            } else {
                result.plan = "Token Plan"
                for (key,minutes) in [("per5Hour",300),("per1Day",1440),("per1Week",10080),("per1Month",43200)] {
                    let percentage = number(data[key+"Percentage"]).map{$0*100}
                    if let w = window(minutes,percentage,data[key+"ResetTime"],now:now) { result.windows.append(w) }
                }
            }
        case .doubao:
            // Pick one active personal subscription. Never mix a team's
            // budget (or an unrelated platform inference bill) into it.
            let items = (raw["items"] as? [JSON] ?? []).filter {
                $0["subscribed"] as? Bool == true && field($0,"error")==nil
            }
            for product in ["agent-plan","coding-plan"] {
                guard let plan = items.first(where:{ $0["product"] as? String == product }),
                      let periods = plan["periods"] as? [JSON] else { continue }
                for row in periods {
                    guard let label = row["label"] as? String,
                          let minutes = ["5h":300,"daily":1440,"weekly":10080,"monthly":43200,"session":300][label],
                          !result.windows.contains(where:{$0.minutes==minutes}) else { continue }
                    let pct = number(row["percent"]), total = number(row["total"])
                    if row["total"] != nil && (total ?? 0)==0 {continue}
                    let used = number(row["used"]) ?? (row["used"]==nil && pct==0 ? 0:nil)
                    if let w = window(minutes,pct,row["reset_at"],now:now,
                                      used:used,total:total,unit:product=="agent-plan" ? "AFP":"requests") {
                        result.windows.append(w)
                    }
                }
                if !result.windows.isEmpty {
                    result.plan = product == "agent-plan" ? "Agent Plan":"Coding Plan"
                    break
                }
            }
        case .tencent:
            guard let data = raw["Response"] as? JSON,
                  let status = data["PackageStatus"] as? String, ["active","used_up"].contains(status)
            else { throw ProviderFailure.unavailable }
            result.plan = data["ProductType"] as? String == "personal-hunyuan" ? "HY Token Plan":"Token Plan"
            let total = number(data["TotalCredits"])
            // PeriodEndDate can refer to one installment of a multi-period
            // package. Avoid showing a reset for the entire package then.
            let currentPeriod = total == number(data["CycleCredits"]) || number(data["TotalCycles"]) == 1
            if let w = window(currentPeriod ? 43200:0,nil,currentPeriod ? data["PeriodEndDate"]:nil,
                              now:now,used:number(data["TotalUsed"]),total:total,unit:"Credits") {
                result.windows = [w]
            }
            result.aggregate = tencentAggregate(data,now:now)
        case .deepseek,.baidu,.hermes,.openclaw,.opencode,.cursor,.copilot,.workbuddy: throw ProviderFailure.unsupported
        }
        guard !result.windows.isEmpty else { throw ProviderFailure.invalidResponse }
        result.windows.sort { ($0.minutes,$0.unit=="MCP" ? 1:0) < ($1.minutes,$1.unit=="MCP" ? 1:0) }
        return result
    }

    private static func grok(_ raw: JSON, now: Date) -> ProviderWindow? {
        let config = raw["config"] as? JSON ?? raw
        let period = field(config,"currentPeriod","current_period","billingCycle") as? JSON ?? config
        let start = field(period,"start","billingPeriodStart") ?? config["billingPeriodStart"]
        let end = field(period,"end","billingPeriodEnd") ?? field(config,"billingPeriodEnd","resetsAt","resets_at")
        let kind = (field(period,"type","period_type","periodType","period") as? String ?? "").lowercased()
        var minutes = 0
        if kind.hasSuffix("weekly") {minutes=10080}
        else if kind.hasSuffix("monthly") {minutes=43200}
        else if kind.hasSuffix("daily") {minutes=1440}
        else if let a=timestamp(start),let b=timestamp(end) {
            switch b.timeIntervalSince(a)/86400 {
            case 0.9...1.1: minutes=1440
            case 6.9...7.1: minutes=10080
            case 27.9...31.1: minutes=43200
            default: break
            }
        }
        if let pct = number(field(config,"creditUsagePercent","credit_usage_percent")) {
            return window(minutes,pct,end,now:now)
        }
        if raw["status"] as? String=="ok",let pct=number(field(config,"usedPercent","used_percent")) {
            return window(minutes,pct,end,now:now)
        }
        let usage = config["usage"] as? JSON ?? [:]
        guard let used=number(field(config,"used","totalUsed") ?? field(usage,"totalUsed","includedUsed")),
              let total=number(config["monthlyLimit"]),total>0 else {return nil}
        return window(minutes==0 ? 43200:minutes,100*(used/total),end,now:now)
    }

    private static func bailian(_ raw: JSON) throws -> JSON {
        var data=raw
        for _ in 0..<4 {
            if field(data,"Success","success") as? Bool == false || data["hasQuotaData"] as? Bool == false {
                throw ProviderFailure.unavailable
            }
            guard let payload=field(data,"Data","data","Result","result") else {break}
            if let nested=payload as? JSON {data=nested}
            else if let s=payload as? String,s.utf8.count<=65536,let nested=dict(Data(s.utf8)) {data=nested}
            else {break}
        }
        return data
    }

    private static func kimi(_ response: JSON, now: Date) -> [ProviderWindow] {
        let raw = response["data"] as? JSON ?? response
        var windows = [Int:ProviderWindow]()
        func reset(_ row:JSON)->Any? {field(row,"resetTime","reset_time","resetAt","reset_at")}
        func include(_ minutes:Int, _ detail:JSON, _ fallback:Any?=nil) {
            guard windows[minutes]==nil else {return}
            let total=number(field(detail,"limit","limitValue","limit_value","total","totalValue","total_value","quota","max"))
            var used=number(field(detail,"used","usedValue","used_value","usedAmount","used_amount","currentValue","current_value","consumed"))
            if used==nil,let total,let left=number(field(detail,"remaining","remainingValue","remaining_value")) {
                guard left<=total else {return}
                used=total-left
            }
            let pct=percent(field(detail,"percent","percentage","usedPercent","used_percent","usagePercentage","usage_percentage"))
            windows[minutes]=window(minutes,pct,reset(detail) ?? fallback,now:now,used:used,total:total,unit:"requests")
        }
        // The older Code API puts the authoritative weekly usage outside
        // limits. Never add the same window a second time from ratio pools.
        if let detail=raw["usage"] as? JSON {
            let title=(field(detail,"name","label","title") as? String ?? "").lowercased()
            if title.contains("hour") || title.contains("小时") {include(300,detail)}
            else if title.contains("month") || title.contains("月") {include(43200,detail)}
            else {include(10080,detail)}
        }
        let entries = field(raw,"limits","limitInfos","limit_infos","rateLimits","rate_limits","windows") as? [JSON] ?? []
        for entry in entries.prefix(32) {
            let period=field(entry,"window","period","timeWindow","time_window","rateLimit","rate_limit") as? JSON ?? entry
            let detail=field(entry,"detail","usage","quota") as? JSON ?? entry
            guard let unit=field(period,"timeUnit","time_unit","unit","windowUnit","window_unit") as? String,
                  let suffix=unit.uppercased().split(separator:"_").last,
                  let scale=["MINUTE":1,"HOUR":60,"DAY":1440,"WEEK":10080,"MONTH":43200][String(suffix)],
                  let count=tokens(field(period,"duration","windowDuration","window_duration","size","length","value")),count<=43200 else {continue}
            let minutes=count*scale
            if [300,1440,10080,43200].contains(minutes) {include(minutes,detail,reset(period))}
        }
        // limit_month_code is part of the total monthly pool.
        if let pools = raw["usages"] as? JSON {
            for (name,duration) in [("limit_5h",300),("limit_7d",10080),("limit_month_total",43200)] where windows[duration]==nil {
                guard let row = pools[name] as? JSON else { continue }
                let ratio = number(field(row,"used_ratio","usedRatio"))
                windows[duration] = window(duration,ratio.map{$0*100},reset(row),now:now)
            }
        }
        return Array(windows.values)
    }

    private static func minimax(_ raw: JSON, now: Date) -> [ProviderWindow] {
        let rows = raw["model_remains"] as? [JSON] ?? []
        let textRows=rows.filter {
            let model=($0["model_name"] as? String ?? "").lowercased()
            return !model.contains("video") && !model.contains("voice") && !model.contains("audio")
        }
        guard let row = textRows.first(where:{ $0["model_name"] as? String == "general" }) ??
                (textRows.count == 1 ? textRows.first : nil) else { return [] }
        var windows = [ProviderWindow]()
        for (prefix,resetKey,minutes) in [("current_interval_","end_time",300),("current_weekly_","weekly_end_time",10080)] {
            let status = number(row[prefix+"status"])
            let remaining=percent(row[prefix+"remaining_percent"])
            if status==3 {
                // Code's status 3 means unlimited. Token Plan may report
                // status 3 with a concrete, depleted remaining percentage.
                guard row[prefix+"used_percent"]==nil,let remaining,remaining<100 else {continue}
            } else if let status,status != 1 && status != 2 {continue}
            // Legacy usage_count historically meant both used and remaining.
            // Only explicit percentages have an unambiguous direction.
            let total=percent(row[prefix+"total_percent"]).flatMap{$0>0 ? $0:nil} ?? 100
            let used = percent(row[prefix+"used_percent"]).map{100*($0/total)} ?? remaining.map{100-$0}
            if let w = window(minutes,used,row[resetKey],now:now) { windows.append(w) }
        }
        return windows
    }

    private static func tokens(_ raw: Any?) -> Int? {
        guard let n = number(raw), n <= 1e12, n.rounded() == n else { return nil }
        return Int(n)
    }

    private static func tencentAggregate(_ row: JSON, now: Date) -> ProviderEvent? {
        guard let reported = tokens(row["InputToken"]), let output = tokens(row["OutputToken"]),
              let cached = tokens(row["CacheToken"]) else { return nil }
        // Some providers include hits in InputToken and some bill separately.
        // Never guess the denominator when both interpretations are possible.
        let sum = tokens(row["TotalToken"]) ?? (cached == 0 && row["TotalToken"] == nil ? reported+output : nil)
        guard let sum, sum > 0, sum <= 1_000_000_000_000,
              sum == reported+output || sum == reported+cached+output, sum-output >= cached else { return nil }
        return ProviderEvent(id:"plan:tencent:aggregate",date:now,total:sum,input:sum-output,output:output,
                             hit:cached,miss:sum-output-cached)
    }

    private static func glmDetail(_ raw: JSON, day: Date, now: Date) -> [ProviderEvent]? {
        guard raw["success"] as? Bool != false, number(raw["code"]) == 200,
              let data = raw["data"] as? JSON, let usage = data["modelUsage"] as? JSON,
              let labels = field(usage,"xTime","x_time") as? [String], labels.count <= 24,
              let rows = usage["modelDataList"] as? [JSON], rows.count <= 80 else { return nil }
        return glmEvents(rows,labels:labels,day:day,now:now)
    }

    private static func glmStats(_ raw: JSON, now: Date) -> [ProviderEvent] {
        guard raw["success"] as? Bool != false, number(raw["code"]) == 200,
              let data = raw["data"] as? JSON, let labels = field(data,"x_time","xTime") as? [String],
              let models = data["modelDataList"] as? [JSON], labels.count <= 48, models.count <= 80
        else { return [] }
        return glmEvents(models,labels:labels,day:nil,now:now)
    }

    private static func glmEvents(_ models: [JSON], labels: [String], day: Date?, now: Date) -> [ProviderEvent] {
        let parser = PlanTransport.chinaTime("yyyy-MM-dd HH:mm")
        let prefix = day.map{ PlanTransport.chinaTime("yyyy-MM-dd").string(from:$0) + " " }
        let dates = labels.map { label -> Date? in
            var hour = label
            if let prefix, [5,8].contains(hour.count) {hour = prefix + hour}
            if hour.count == 19 && hour.hasSuffix(":00") { hour = String(hour.dropLast(3)) }
            guard hour.count == 16, hour.hasSuffix(":00"), let date = parser.date(from:hour),
                  parser.string(from:date) == hour, date <= now, now.timeIntervalSince(date) < 48*3600,
                  day == nil || PlanTransport.chinaCalendar.startOfDay(for:date) == day else { return nil }
            return date
        }
        // Model totals and a separate cache breakdown can describe the
        // same calls. Pick one representation per hour.
        let parts = ["cached_input":"cachedInputTokensUsage","cachedInput":"cachedInputTokensUsage",
                     "cache_input":"cachedInputTokensUsage","cacheInput":"cachedInputTokensUsage",
                     "uncached_input":"uncachedInputTokensUsage","uncachedInput":"uncachedInputTokensUsage",
                     "output":"outputTokensUsage","output_tokens":"outputTokensUsage","outputTokens":"outputTokensUsage",
                     "缓存":"cachedInputTokensUsage","未缓存":"uncachedInputTokensUsage","输出":"outputTokensUsage"]
        var rows = [JSON](), split: JSON = ["modelName":"GLM"]
        for row in models {
            let code = row["modelCode"] as? String ?? ""
            let name = row["modelName"] as? String ?? ""
            if let key = parts[code] ?? parts[name] {
                split[key] = row["totalTokensUsage"] ?? row["tokensUsage"] ?? row[key]
            } else { rows.append(row) }
        }
        let named = rows.compactMap { row -> (JSON,String)? in
            guard let model = modelID(row["modelName"]) ?? modelID(row["modelCode"]) else {return nil}
            return (row,model)
        }
        func event(_ row:JSON, _ model:String, _ index:Int, _ date:Date) -> ProviderEvent? {
            func value(_ key: String) -> Int? {
                guard let list = row[key] as? [Any], list.count == dates.count else { return nil }
                return tokens(list[index])
            }
            let id = "plan:glm:\(Int(date.timeIntervalSince1970)):" + model
            let total = value("totalTokensUsage") ?? value("tokensUsage")
            if let hit = value("cachedInputTokensUsage"), let miss = value("uncachedInputTokensUsage"),
               let output = value("outputTokensUsage"), hit+miss+output > 0,
               total == nil || total == hit+miss+output {
                return ProviderEvent(id:id,date:date,total:hit+miss+output,input:hit+miss,
                                     output:output,hit:hit,miss:miss,model:model)
            }
            guard let total,total>0 else {return nil}
            return ProviderEvent(id:id,date:date,total:total,model:model)
        }
        var events = [ProviderEvent]()
        for (i,date) in dates.enumerated() {
            guard let date else { continue }
            let details=named.compactMap{event($0.0,$0.1,i,date)}
            if split.count==4,let summary=event(split,"GLM",i,date),
               rows.isEmpty || (details.contains{$0.hit==nil} && details.reduce(0,{$0+$1.total})==summary.total) {
                events.append(summary)
            } else {events.append(contentsOf:details)}
        }
        return events
    }

    private static func arkStats(_ raw: JSON, now: Date) -> [ProviderEvent] {
        guard let rows = raw["details"] as? [JSON], rows.count <= 10000 else { return [] }
        return rows.compactMap { row -> ProviderEvent? in
            guard row["unit"] as? String == "Tokens",
                  let billing = row["billing_type"] as? String, ["WithinPlan","OutsideOfPlan"].contains(billing),
                  let date = timestamp(row["time"]), date <= now, now.timeIntervalSince(date) < 7*86400,
                  let total = tokens(row["usage"]), total > 0 else { return nil }
            let model = modelID(row["object_name"])
            let id = "plan:ark:\(Int(date.timeIntervalSince1970)):\(billing):" + (model ?? "unknown")
            return ProviderEvent(id:id,date:date,total:total,model:model)
        }
    }

    private static func modelID(_ value: Any?) -> String? {
        guard let model = value as? String, !model.isEmpty, model.utf8.count <= 80,
              model.allSatisfy({ $0.isLetter || $0.isNumber || "-_. ".contains($0) }) else { return nil }
        return model
    }
}
