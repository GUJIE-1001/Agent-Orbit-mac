import Foundation
import Darwin
signal(SIGPIPE,SIG_IGN)
func require(_ truth:Bool, _ message:String) {
    if !truth {print("FAIL",message);exit(1)}
    print("ok •",message)
}
let g=GeminiEvents()
for msg in [
    "20261230-041955.382 [Stream] SEND#2: commitRequest",
    "20261230-041956.382 [Stream] SEND#3: commitRequest",
    "20261230-042001.382 [Stream] [5.000s] Loop exited with error for cancelled session. Skipping.",
    "20261230-042039.937 [Stream] [44.556s] RECV#48: isMessageTreeCompleted=true",
    "20261230-042042.203 [Stream] [46.821s] RECV#51: isMessageTreeCompleted=true",
    "20261230-042042.232 [Stream] [46.851s] Loop exited normally after 52 responses",
    "20261230-042042.547 Quota info updated, 0 modes over quota",
    "20261230-042042.898 ChatStore: Async response completed. isCompleted=true isAborted=false"
] {g.consume(msg)}
require(g.running.isEmpty && g.events.map(\.end) == [.stop,.done] && g.count==0,"Gemini parallel cancellation, success and deduplication")
let q=Quota.parse(["limit_id":"codex","primary":["used_percent":32,"window_minutes":300,"resets_at":Date().timeIntervalSince1970+600],"secondary":["used_percent":10,"window_minutes":10080,"resets_at":1]],date:Date())
require(q?.first?.left == 68 && q?.second == nil,"remaining and expired windows")
require(Quota.parse(["five_hour":["utilization":10,"resets_at":Date().timeIntervalSince1970+10]],date:Date(),claude:true)?.first?.left==90,"Claude recognized schema")
require(Quota.parse([:],date:Date(),claude:true)==nil,"empty is not zero")
require(Quota.parse(["five_hour":["utilization":true,"resets_at":Date().timeIntervalSince1970+600]],date:Date(),claude:true)==nil,"boolean is not a percentage")
func testClaudeSubscription() throws {
    let dir=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/.claude-"+UUID().uuidString)
    defer {try? fm.removeItem(at:dir)}
    let file=dir.appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
    try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
    let logs=ClientLogs(root:dir.path)
    var snap=Snapshot(),samples=[JSON]()
    func sample(_ usage:Any) throws {
        let date=Date().addingTimeInterval(Double(samples.count)-5)
        samples.append(["t":date.timeIntervalSince1970,"u":usage])
        try JSONSerialization.data(withJSONObject:["samples":samples]).write(to:file)
        try fm.setAttributes([.modificationDate:date],ofItemAtPath:file.path)
        logs.update(&snap)
    }
    try sample(JSON())
    require(snap.claude==nil,"empty Claude usage")
    try sample(["seven_day":["utilization":35,"resets_at":Date().timeIntervalSince1970+600]])
    require(snap.claude?.second?.left==65 && snap.claude?.plan==nil,"Claude usage appears without restart or guessed plan")
    try sample(NSNull())
    require(snap.claude==nil,"discard previous Claude quota after plan change")
    try sample(["subscription_type":"Free"])
    require(snap.claude?.plan=="Free" && snap.claude?.valid==false,"Free membership can be displayed without inventing limits")
    let tick=Date().addingTimeInterval(-120)
    let until=tick.addingTimeInterval(3600).timeIntervalSince1970
    func sampleAt(_ offset:Double,_ n:Double,_ org:String)->JSON {
        ["org":org,"t":Int64(tick.addingTimeInterval(offset).timeIntervalSince1970*1000),
         "u":["subscription_type":"max_20x","seven_day":["utilization":n,"resets_at":until]]]
    }
    let history=[sampleAt(0,20,"one"),sampleAt(15,1,"two"),sampleAt(30,1.25,"two")]
    try JSONSerialization.data(withJSONObject:["samples":history]).write(to:file)
    try fm.setAttributes([.modificationDate:tick],ofItemAtPath:file.path)
    logs.update(&snap)
    require(snap.claude?.plan=="Max" && snap.claudeReadings.map(\.used)==[10_000,12_500],
            "Claude history restricts fractional samples to the current organization")
    require(abs((snap.claudeSample ?? .distantPast).timeIntervalSince(tick)-30)<0.002,
            "Claude millisecond sample timestamps")
    require(Quota.claudeBadge("Claude Ultra")=="Ultra" && Quota.subscription(["plan":"Ultra"],claude:true)=="Ultra",
            "Ultra from either sidebar or usage metadata")
}
try testClaudeSubscription()
require(Quota.parse(["limit_id":"other","primary":["used_percent":32,"resets_at":Date().timeIntervalSince1970+10]],date:Date()) == nil,"unrelated limits are ignored")
if let m=MemorySample.read() {print("system",m.value,m.state)}
if CommandLine.arguments.contains("--local") {
    let codex=CodexReader()
    let x=codex.update()
    print("Codex read",codex.available,"running",codex.current.count,"left",x?.primary?.left ?? -1,x?.week?.left ?? -1,"plan",x?.plan ?? "-")
    for j in codex.current {print("job",j.app,elapsed(-j.start.timeIntervalSinceNow))}
    let log=ClientLogs()
    var s=Snapshot()
    log.update(&s)
    print("Gemini",s.geminiAvailable,s.overview(.gemini),s.geminiSample.map{hm($0)} ?? "-", "Claude",s.claudeSample.map{hm($0)} ?? "-",s.overview(.claude),"GPT logs",s.cgLog,"other jobs",s.jobs.count)
    require(codex.events.isEmpty && log.events.isEmpty,"No completion replay on first scan")
}
if CommandLine.arguments.contains("--live") {
    let l=LiveQuery.run()
    print("RPC",l?.first?.left ?? -1,l?.second?.left ?? -1)
    require(l?.valid==true,"Codex read-only RPC")
}

let future=Date().addingTimeInterval(3600)
let weeklyOnly=Quota.parse(["limit_id":"codex","primary":["used_percent":10,"window_minutes":10080,"resets_at":Int(future.timeIntervalSince1970)]],date:Date())
require(weeklyOnly?.primary==nil && weeklyOnly?.second?.left==90,"Codex weekly-only limit populates one weekly row")
func checkAccounts() {
    let now=Date(),short=Int(now.timeIntervalSince1970+600),week=Int(now.timeIntervalSince1970+36000)
    let hourly:JSON=["usedPercent":65,"windowDurationMins":300,"resetsAt":short]
    let weekly:JSON=["usedPercent":12,"windowDurationMins":10080,"resetsAt":week]
    func codex(_ plan:String,_ p:JSON,_ w:JSON?)->Quota? {
        var row:JSON=["planType":plan,"limitId":"codex","primary":p]
        row["secondary"]=w
        return Quota.parse(row,date:now)
    }
    for plan in ["pro","pro_lite","ProLite","chatgpt-pro","pro_5x","pro_20x"] {
        let q=codex(plan,hourly,weekly)
        require(q?.plan=="Pro" && q?.limits(.openAI).map(\.left)==[88],"Codex \(plan) uses weekly balance")
    }
    for plan in ["plus","team","business","free","enterprise","unknown"] {
        let q=codex(plan,hourly,weekly)
        require(q?.limits(.openAI).map(\.left)==[35,88],"Codex \(plan) keeps both reported windows")
    }
    require(codex("Plus",weekly,hourly)?.limits(.openAI).map(\.left)==[35,88] &&
            codex("Free",weekly,nil)?.limits(.openAI).map(\.left)==[88],"weekly primary and alternate order")
    var expired=hourly
    expired["resetsAt"]=short-720
    require(codex("plus",expired,weekly)?.limits(.openAI).map(\.left)==[88],"expired session does not get a placeholder")
    let pro=codex("Pro",hourly,nil)
    require(pro?.limits(.openAI).isEmpty==true && pro?.first?.left==35,"Pro hides 5h in overview, keeps a fallback for the notch")
    for plan in ["Pro","Max","Max 5x","Max 20×","Team","Enterprise","Free"] {
        let q=Quota.parse(["subscription_type":plan,"five_hour":["utilization":80,"resets_at":short],
                           "seven_day":["utilization":45,"resets_at":week]],date:now,claude:true)
        require(q?.plan==Quota.claudeBadge(plan) && q?.limits(.claude).map(\.left)==[20,55],"Claude \(plan) badge and quota windows")
    }
    require(Quota.claudeBadge("Upgrade to Max")==nil && Quota.claudeBadge("")==nil &&
            Quota.claudeBadge("Free plan")=="Free","Claude rejects upsells and missing membership")
    var active=Quota(week:WindowLimit(left:92,reset:future,minutes:10080),date:now,plan:"Pro")
    var sample=active
    sample.plan=nil
    require(GeminiUsage.resolved(sample,previous:active).plan=="Pro","matching native and browser week")
    var ultra=active
    ultra.plan="Ultra 5×"
    sample.plan="Ultra";sample.live=true
    require(GeminiUsage.resolved(sample,previous:ultra).plan=="Ultra 5×","Google One verification stays in the same week")
    ultra.googleTag="old"
    sample.googleTag="new"
    require(GeminiUsage.resolved(sample,previous:ultra).plan=="Ultra","changing Google accounts never inherits a verified multiplier")
    sample.googleTag="old"
    sample.week=WindowLimit(left:21,reset:future.addingTimeInterval(1),minutes:10080)
    require(GeminiUsage.resolved(sample,previous:ultra).plan=="Ultra","different reset cannot inherit Ultra multiplier")
    sample=active
    require(GeminiUsage.resolved(sample,previous:ultra).plan=="Pro","explicit downgrade replaces Ultra")
    sample.live=true; sample.plan=nil
    require(GeminiUsage.resolved(sample,previous:ultra).plan==nil,"missing browser tier clears Google One verification")
    sample.live=false
    active.week=WindowLimit(left:5,reset:future.addingTimeInterval(3600),minutes:10080)
    require(GeminiUsage.resolved(sample,previous:active).plan==nil,"no subscription copied from another weekly window")
    let five:JSON=["id":"gemini-5h","window":"5h","remaining_fraction":0.73,"reset_time":short]
    let seven:JSON=["id":"gemini-weekly","window":"weekly","remaining_fraction":0.33,"reset_time":week]
    func gravity(_ items:[JSON])->Quota? {
        let unrelated:JSON=["id":"3p-5h","window":"5h","remaining_fraction":0.99,"reset_time":short]
        let groups:[JSON]=[["name":"Claude and GPT models","buckets":[unrelated]],["name":"Gemini Models","buckets":items]]
        return AntigravityUsage.parse(["status":"SUCCESS","command":["name":"usage","data":["groups":groups]]],now:now)
    }
    let tag="59798a28-d106-49ad-9a4c-fea296a54070:JbWBrIA4OtOgy+yPDjARJF7LyTU3zrGZGGOmaAn+dfU="
    let login=Data("Signed in as Tester@example.invalid (Google OAuth).\n".utf8)
    require(AntigravityUsage.matches(login,tag:tag),"matching CLI login and browser tag ignore case")
    require(!AntigravityUsage.matches(login,tag:"") &&
            !AntigravityUsage.matches(login,tag:"invalid:"+tag.suffix(44)),"invalid comparison tags cannot grant a badge")
    for line in ["Signed in as other@example.invalid","Signed in as tester+work@example.invalid","Not signed in",
                 "Signed in as tester@example.invalid\nSigned in as other@example.invalid","Contact tester@example.invalid"] {
        require(!AntigravityUsage.matches(Data(line.utf8),tag:tag),"reject mismatched, missing and ambiguous CLI account")
    }
    let g=gravity([seven,five])
    require(g?.limits(.gemini).map(\.left)==[73,33] && g?.plan==nil && g?.week?.reset==Date(timeIntervalSince1970:Double(week)),
            "Antigravity uses the correct model family and independent reset dates")
    require(gravity([seven])?.limits(.gemini).map(\.left)==[33] && gravity([])==nil,"Antigravity partial and missing data")
    for invalid in [true,-1.0,1.1,"0.9"] as [Any] {
        var bad=five;bad["remaining_fraction"]=invalid
        require(gravity([bad])==nil,"Antigravity rejects invalid ratios")
    }
    var old=five;old["reset_time"]=short-900
    var disabled=five;disabled["disabled"]=true
    require(gravity([old,disabled])==nil,"Antigravity expired and disabled buckets")
}
checkAccounts()
require(GeminiUsage.planPage(GeminiUsage.planURL) && GeminiUsage.planPage(URL(string:"https://one.google.com/settings?expand=upgrade")!),
        "only Google One plan settings")
for url in ["https://one.google.com/settings?expand=upgrade&authuser=1","https://one.google.com/u/2/settings?expand=upgrade",
            "https://one.google.com/settings","https://one.google.com.example.org/settings?expand=upgrade",
            "https://payments.google.com/settings?expand=upgrade","http://one.google.com/settings?expand=upgrade"] {
    require(!GeminiUsage.planPage(URL(string:url)!),"skip other account, origin or page")
}
require(GeminiUsage.currentHeading("当前计划") && GeminiUsage.currentHeading("Current plan") &&
        !GeminiUsage.currentHeading("升级选项") && !GeminiUsage.currentHeading("Upgrade options") &&
        !GeminiUsage.currentHeading("Your current plan has expired"),"current plan heading excludes upgrade offers")
for (title,expected) in [("Google AI Pro 套餐 (5TB)","Pro"),("Google AI Ultra（5x）","Ultra 5×"),
                        ("Google AI Ultra 20×","Ultra 20×"),("Google AI Ultra (20 TB)","Ultra 5×"),
                        ("Google AI Ultra 套餐 (30TB)","Ultra 20×"),("Google AI Ultra 5 倍","Ultra 5×"),
                        ("Google AI Ultra 5x (30 TB)","Ultra"),("Google AI Ultra 120 TB","Ultra"),
                        ("Google AI Ultra $99.99","Ultra")] {
    require(GeminiUsage.planTitle(title)==expected,"Google One title \(title)")
}
for other in ["$99.99","20 TB","Google AI Ultra upgrade offer","Switch to Google AI Ultra 5x",
              "Google AI Pro 升级到 Google AI Ultra 5x","Previous subscription Google AI Ultra 20x"] {
    require(GeminiUsage.planTitle(other)==nil,"Google One ignores price, storage alone, previous plans and ads")
}
let nowISO=ISO8601DateFormatter()
let local=TimeZone(identifier:"Europe/Rome")!
var cal=Calendar(identifier:.gregorian)
cal.timeZone=local
let start=nowISO.date(from:"2026-12-30T05:18:00+01:00")!
let later=nowISO.date(from:"2026-12-30T16:36:00+01:00")!
let resets=nowISO.date(from:"2026-12-30T05:41:00+01:00")!
let nextWeek=nowISO.date(from:"2027-01-05T06:41:00+01:00")!
let gem1=GeminiUsage.parse(["方案的用量限额 更新时间：6 分钟前 当前用量","已使用 23%","已使用 23%","重置时间：05:41 每周限额 已使用 2% 重置时间：1月5日06:41 使用 AI 点数 剩余点数：0"],now:start,calendar:cal)
require(gem1?.primary?.left==77 && gem1?.week?.left==98 && gem1?.primary?.reset==resets && gem1?.week?.reset==nextWeek && gem1?.date==start.addingTimeInterval(-360),"Gemini 23% used and next year's weekly reset")
let gem2=GeminiUsage.parse(["更新时间：刚刚","当前用量","已使用 0%","重置时间：20:41","每周限额","已使用 2%","重置时间：1月5日06:41"],now:later,calendar:cal)
require(gem2?.primary?.left==100 && gem2?.week?.left==98 && gem2?.week?.reset==nextWeek,"Gemini zero used and split labels")
let desktop=GeminiUsage.parse(["Current plan Google AI Ultra 20×","Current usage 5% used Resets at 5:55 PM","Weekly limit 3% used Resets at Jan 5, 6:41 AM"],now:later,calendar:cal)
require(desktop?.plan=="Ultra 20×" && gem2?.plan==nil,"desktop current plan only")
let gem3=GeminiUsage.parse(["当前用量 已使用 50％ 重置时间：01:08 每周限额 已使用 99% 重置时间：1月5日06:41"],now:nowISO.date(from:"2026-12-30T23:11:00+01:00")!,calendar:cal)
require(gem3?.primary?.reset==nowISO.date(from:"2026-12-31T01:08:00+01:00")! && gem3?.week?.left==1,"Midnight rollover and full-width percent")
let expired=GeminiUsage.parse(["当前用量 已使用 23% 重置时间：05:41 每周限额 已使用 2% 重置时间：1月5日06:41"],now:later,calendar:cal)
require(expired?.primary==nil && expired?.week?.left==98,"expired hourly sample stays expired")
require(GeminiUsage.parse(["当前用量 已使用 101% 重置时间：20:41 每周限额 仍有点数可用"],now:later,calendar:cal)==nil,"Invalid values not exposed")

do {
    func matched(_ agent:Agent,_ labels:[String])->Bool {
        PermissionControl.matches(Set(labels.compactMap{PermissionControl.match($0,for:agent)}))
    }
    for agent in Agent.allCases {
        require(matched(agent,["允许一次","拒绝"]) && matched(agent,["Allow for this session","Deny"]) &&
                matched(agent,["Allow","Cancel"]),
                "\(agent.rawValue) actionable permission pairs")
        require(!matched(agent,["Allow"]) && !matched(agent,["OK","Cancel"]) && !matched(agent,["确认","取消"]) &&
                !matched(agent,["please allow once","deny"]) && !matched(agent,["发送","停止生成"]),
                "\(agent.rawValue) no text, lone controls or generic dialogs")
    }
    require(matched(.openAI,["Yes, proceed","No, and tell Codex what to do differently"]) &&
            matched(.gemini,["确认此操作","继续","取消"]) && matched(.gemini,["允许一次","以后再说"]) &&
            matched(.claude,["Allow once","Don’t allow"]),"native client-specific permission buttons")
    let id=UUID(),thread=id.uuidString.lowercased()
    let job=Job(id:"turn",agent:.openAI,title:"Orbit",start:Date(),isCodex:true,threadID:id)
    let route=PermissionRequest.destination
    require(route(.openAI,nil,"Orbit",[job])?.absoluteString=="codex://threads/"+thread &&
            route(.openAI,nil,"Other",[job])==nil && route(.openAI,nil,"Orbit",[job,job])==nil,
            "only one matching thread can supply a Codex link")
    let url=URL(string:"https://claude.ai/chat/"+thread+"?q=discard")
    require(route(.claude,url,"",[])?.absoluteString=="claude://claude.ai/chat/"+thread &&
            route(.claude,URL(string:"https://claude.ai.example/chat/"+thread),"",[])==nil &&
            route(.claude,URL(string:"https://claude.ai/chat/new"),"",[])==nil &&
            route(.gemini,url,"",[])==nil,"only validated native routes, no query strings or cross-client links")
    var tracker=QuestionTracker()
    let ask:JSON=["type":"function_call","name":"request_user_input_async","call_id":"call_one"]
    let sent:JSON=["type":"function_call_output","call_id":"call_one","output":"{\"accepted\":true}"]
    let second:JSON=["type":"function_call","name":"request_user_input","call_id":"call_two"]
    let reply:JSON=["type":"message","role":"user","content":[["type":"input_text","text":
        #"<send_user_message_question_reply>[{"questionItemId":"[\"request_user_input_async\",\"call_one\",0]"}]</send_user_message_question_reply>"#]]]
    for event in [ask,ask,sent,second] {tracker.consume(event)}
    require(tracker.pending==["call_one","call_two"],"async tool acceptance is not an answer; deduplicate call IDs")
    var fake=reply;fake["role"]="assistant";tracker.consume(fake)
    require(tracker.pending.count==2,"ignore quoted replies")
    tracker.consume(reply)
    require(tracker.pending==["call_two"],"only the matching async reply clears")
    tracker.consume(["type":"function_call_output","call_id":"call_two","output":"{}"])
    require(tracker.pending.isEmpty,"synchronous answer clears")
    let file=URL(fileURLWithPath:"build").appendingPathComponent("qa-\(UUID().uuidString).jsonl")
    defer {try? fm.removeItem(at:file)}
    func line(_ value:JSON,_ t:Double=1000)->Data {
        try! JSONSerialization.data(withJSONObject:["timestamp":t,"type":"response_item","payload":value])+Data([10])
    }
    let bytes=line(ask)
    try! (line(second,800)+bytes.dropLast(4)).write(to:file)
    tracker.update(file.path,since:Date(timeIntervalSince1970:999))
    require(tracker.pending.isEmpty,"ignore a prior turn and partial records")
    let update=try! FileHandle(forWritingTo:file)
    try! update.seekToEnd()
    try! update.write(contentsOf:bytes.suffix(4)+line(sent))
    tracker.update(file.path,since:Date(timeIntervalSince1970:999))
    require(tracker.pending==["call_one"],"resumed incremental question")
    try! update.write(contentsOf:line(reply))
    try! update.close()
    tracker.update(file.path,since:Date(timeIntervalSince1970:999))
    require(tracker.pending.isEmpty,"answers parsed even with no new questions")
}

let claude=VisibleStatus()
var run=ChatControls()
run.button("语音输入",agent:.claude)
run.button("停止回复",agent:.claude)
var done=ChatControls()
done.button("语音输入",agent:.claude)
done.button("使用语音模式",agent:.claude)
done.announcement("Claude 已完成回复")
require(run.state == .busy && done.state == .finished,"Claude desktop active and completed controls")
require(claude.observe(.claude,done.state,at:start)==nil && !claude.active,"old reply ignored on launch")
require(claude.observe(.claude,run.state,at:start)==nil && claude.active,"Claude in progress")
require(claude.observe(.claude,done.state,at:later)?.end == .done && !claude.active && claude.observe(.claude,done.state,at:later)==nil,"Claude confirmed completion, exactly once")

