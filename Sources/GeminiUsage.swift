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
        return Quota(primary:p,week:s,date:stamp)
    }
    // Store only the time and the two numerical allowances. Never store window text.
    static let key="geminiUsageV2"
    static func cache(_ q:Quota) {
        var record:[String:Double]=["at":q.date.timeIntervalSince1970,"browser":q.live ? 1:0]
        for (k,v) in [("session",q.primary),("week",q.week)] {
            if let v=v {
                record[k]=Double(v.left)
                record[k+"Reset"]=v.reset.timeIntervalSince1970
            }
        }
        defaults.set(record,forKey:key)
    }
    static func cached(from store:UserDefaults=defaults)->Quota? {
        guard let values=store.dictionary(forKey:key) as? [String:NSNumber],let date=unix(values["at"]),date<=Date().addingTimeInterval(60) else {return nil}
        func window(_ k:String,_ m:Int)->WindowLimit? {
            guard let value=values[k]?.intValue,(0...100).contains(value),let end=unix(values[k+"Reset"]),end>Date(),
                  end.timeIntervalSince(date)<=Double(m*60+7200) else {return nil}
            return WindowLimit(left:value,reset:end,minutes:m)
        }
        let q=Quota(primary:window("session",300),week:window("week",10080),date:date,live:values["browser"]?.intValue==1)
        return q.valid ? q:nil
    }
}
