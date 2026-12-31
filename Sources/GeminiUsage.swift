import Foundation

// Parse only the settings window named "Usage limits". The percentage represents
// consumption. AI credits and other percentages after the weekly section are ignored.
enum GeminiUsage {
    static func match(_ pattern:String,_ input:String) -> [String]? {
        guard let re=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive,.dotMatchesLineSeparators]),
              let m=re.firstMatch(in:input,range:NSRange(input.startIndex...,in:input)) else {return nil}
        return (0..<m.numberOfRanges).map{ n in
            guard let r=Range(m.range(at:n),in:input) else {return ""}
            return String(input[r])
        }
    }
    private static func readingTime(_ s:String,_ now:Date)->Date {
        guard let v=match(#"(?:更新时间|更新時間|last updated|updated)\s*[:：]?\s*(\d+)\s*(分钟|分鐘|min(?:ute)?s?|小时|小時|hours?|hrs?|秒|seconds?|secs?)"#,s),let n=Double(v[1]) else {return now}
        let u=v[2].lowercased()
        let unit:Double=(u.hasPrefix("小") || u.hasPrefix("h")) ? 3600:(u.hasPrefix("秒") || u.hasPrefix("s")) ? 1:60
        return now.addingTimeInterval(-min(864000,n*unit))
    }
    private static func reset(_ raw:String,origin:Date,weekly:Bool,calendar cal:Calendar)->Date? {
        let s=raw.replacingOccurrences(of:" ",with:"").lowercased()
        guard let m=match(#"(?:(\d{1,2})月(\d{1,2})日|(\d{1,2})/(\d{1,2}),?|([a-z]{3,9})(\d{1,2}),?)?(上午|下午|晚上|凌晨|中午)?(\d{1,2})[:：](\d{2})(am|pm)?"#,s),
              var hour=Int(m[8]),let minute=Int(m[9]),(0..<60).contains(minute) else {return nil}
        if ["下午","晚上","中午"].contains(m[7]) || m[10]=="pm" {
            if hour<12 {hour+=12}
        } else if (m[7]=="上午" || m[7]=="凌晨" || m[10]=="am") && hour==12 {hour=0}
        guard (0..<24).contains(hour) else {return nil}
        var month=Int(m[1]) ?? Int(m[3])
        var day=Int(m[2]) ?? Int(m[4])
        if !m[5].isEmpty {
            month=["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"].firstIndex(of:String(m[5].prefix(3))).map{$0+1}
            day=Int(m[6])
        }
        var c=cal.dateComponents([.year,.month,.day],from:origin)
        if let m=month,let d=day {c.month=m;c.day=d}
        else if weekly {return nil}
        c.hour=hour;c.minute=minute;c.second=0
        guard var d=cal.date(from:c),cal.component(.day,from:d)==c.day,cal.component(.month,from:d)==c.month else {return nil}
        if d<=origin {
            guard let next=cal.date(byAdding:month == nil ? .day:.year,value:1,to:d) else {return nil}
            d=next
        }
        let maxHours:Double=weekly ? 170:5.1
        guard (0...maxHours*3600).contains(d.timeIntervalSince(origin)) else {return nil}
        return d
    }
    static func parse(_ labels:[String],now:Date=Date(),calendar:Calendar = .current)->Quota? {
        let text=labels.joined(separator:" ").replacingOccurrences(of:"％",with:"%")
        guard text.utf8.count<40000,let start=text.range(of:#"当前用量|目前用量|當前用量|current (?:usage|session)"#,options:[.regularExpression,.caseInsensitive]),
              let division=text.range(of:#"每周限额|每週限額|每周用量|每週用量|weekly (?:limits?|usage)"#,options:[.regularExpression,.caseInsensitive],range:start.upperBound..<text.endIndex) else {return nil}
        let stamp=readingTime(text,now)
        let primary=String(text[start.upperBound..<division.lowerBound])
        let secondary=String(text[division.upperBound...].prefix(300))
        func parsePart(_ section:String,_ weekly:Bool)->WindowLimit? {
            guard let split=section.range(of:#"重置时间|重設時間|重置時間|resets?(?: on| at)?"#,options:[.regularExpression,.caseInsensitive]) else {return nil}
            let pct=String(section[..<split.lowerBound])
            guard !pct.contains("剩余"),!pct.contains("剩餘"),!pct.lowercased().contains("remaining"),
                  let item=match(#"(?:已使用|已用|used)\s*[:：]?\s*(\d{1,3})\s*%|(\d{1,3})\s*%\s*(?:used|已用)"#,pct),
                  let used=Int(item[1]) ?? Int(item[2]),(0...100).contains(used),
                  let end=reset(String(section[split.upperBound...].prefix(42)),origin:stamp,weekly:weekly,calendar:calendar) else {return nil}
            return WindowLimit(left:100-used,reset:end,minutes:weekly ? 10080:300)
        }
        let p=parsePart(primary,false), s=parsePart(secondary,true)
        guard p != nil || s != nil else {return nil}
        let hint=match(#"(?:current plan|当前套餐|目前方案|当前方案)\s*[:：]?\s*((?:Google AI )?(?:Ultra(?:\s*\(?(?:5|20)[x×]\)?)?|Pro|Plus|Free))(?=\s|$)"#,text)
        return Quota(primary:p,week:s,date:stamp,plan:GeminiBasis.plan(hint?[1]))
    }
    static let planURL=URL(string:"https://one.google.com/settings?expand=upgrade&authuser=0&hl=en")!
    static func planPage(_ url:URL)->Bool {
        guard url.scheme=="https",url.host=="one.google.com",url.port==nil,url.user==nil,
              ["/settings","/u/0/settings"].contains(url.path),
              let items=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems else {return false}
        return items.contains{$0.name=="expand" && $0.value=="upgrade"} &&
            items.allSatisfy{$0.name != "authuser" || $0.value=="0"}
    }
    static func currentHeading(_ s:String)->Bool {
        ["current plan","your current plan","current membership","当前计划","当前套餐","当前方案","目前的方案","目前方案","目前的計劃","目前的訂閱方案"].contains(s.trimmingCharacters(in:.whitespacesAndNewlines).lowercased())
    }
    // Only the title immediately below "Current plan" is eligible. The same
    // page advertises other tiers, and a payment amount is not a plan ID.
    static func planTitle(_ title:String)->String? {
        guard title.utf8.count<=160,let m=match(#"^\s*Google AI (Pro|Plus|Ultra)(?=$|[\s(（·-])"#,title),
              match(#"upgrade|offer|change to|switch to|推荐|升级|優惠|优惠|升級|更改|切换|轉換"#,title)==nil else {return nil}
        guard m[1].lowercased()=="ultra" else {return GeminiBasis.plan(m[1])}
        let five=match(#"(?<![\d.])(?:5\s*[x×倍]|20\s*TB)(?![a-z0-9])"#,title) != nil
        let twenty=match(#"(?<![\d.])(?:20\s*[x×倍]|30\s*TB)(?![a-z0-9])"#,title) != nil
        guard five != twenty else {return "Ultra"}
        return five ? GeminiBasis.ultra5.rawValue:GeminiBasis.ultra20.rawValue
    }

    // Only refine Ultra for the same week. Explicit changes, unknown browser
    // responses and new windows do not inherit an older subscription.
    static func resolved(_ next:Quota,previous:Quota?)->Quota {
        var value=next
        guard let a=next.second,let previous,let b=previous.second,abs(a.reset.timeIntervalSince(b.reset))<180 else {return value}
        if let tag=next.googleTag,let prior=previous.googleTag,tag != prior {return next}
        if !next.live,a.reset==b.reset,next.plan==nil || next.plan==previous.plan {value.googleTag=previous.googleTag}
        if (next.plan==nil && !next.live) ||
            (next.plan=="Ultra" && previous.plan?.hasPrefix("Ultra ")==true && a.reset==b.reset) {
            value.plan=previous.plan
        }
        return value
    }
    // Store time, validated allowances and a normalized subscription name.
    static let key="geminiUsageV2"
    static func cache(_ q:Quota) {
        var record:JSON=["at":q.date.timeIntervalSince1970,"browser":q.live ? 1:0]
        record["plan"]=GeminiBasis.plan(q.plan)
        for (k,v) in [("session",q.primary),("week",q.week)] {
            if let v=v {
                record[k]=Double(v.left)
                record[k+"Reset"]=v.reset.timeIntervalSince1970
            }
        }
        defaults.set(record,forKey:key)
    }
    static func cached(from store:UserDefaults=defaults)->Quota? {
        guard let values=store.dictionary(forKey:key),let date=unix(values["at"]),date<=Date().addingTimeInterval(60) else {return nil}
        func window(_ k:String,_ m:Int)->WindowLimit? {
            guard let value=(values[k] as? NSNumber)?.intValue,(0...100).contains(value),let end=unix(values[k+"Reset"]),end>Date(),
                  end.timeIntervalSince(date)<=Double(m*60+7200) else {return nil}
            return WindowLimit(left:value,reset:end,minutes:m)
        }
        let plan=GeminiBasis.plan(values["plan"] as? String)
        let q=Quota(primary:window("session",300),week:window("week",10080),date:date,plan:plan,
                    live:(values["browser"] as? NSNumber)?.boolValue==true)
        return q.valid || (plan != nil && -date.timeIntervalSinceNow<900) ? q:nil
    }
}
