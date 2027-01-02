import Foundation
import Darwin
import ApplicationServices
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
    var almost=five,empty=five
    almost["remaining_fraction"]=0.004;empty["remaining_fraction"]=0
    require(gravity([almost])?.primary?.left==1 && gravity([empty])?.primary?.left==0,
            "a fractional Antigravity balance never masquerades as exhausted")
    let g=gravity([seven,five])
    require(g?.limits(.antigravity).map(\.left)==[73,33] && g?.plan==nil && g?.week?.reset==Date(timeIntervalSince1970:Double(week)),
            "Antigravity uses the correct model family and independent reset dates")
    require(gravity([seven])?.limits(.antigravity).map(\.left)==[33] && gravity([])==nil,"Antigravity partial and missing data")
    require(Agent.find("com.google.antigravity") == .antigravity &&
            Agent.find("com.google.Antigravity") == .antigravity &&
            Agent.find(nil,name:"Antigravity") == .antigravity &&
            Agent.find(Agent.gemini.bundle) == .gemini,"Antigravity and Gemini resolve as distinct native agents")
    var splitSnap=Snapshot()
    splitSnap.gemini=active; splitSnap.antigravity=g
    require(splitSnap.quota(.gemini)==active && splitSnap.quota(.antigravity)==g,"Snapshot stores Gemini and Antigravity quotas independently")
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

do {
    let id=UUID(),ask:JSON=["title":"Which test should run?","options":["Fast","Full"]]
    let data=try! JSONSerialization.data(withJSONObject:["questions":[ask]])
    let arguments=String(decoding:data,as:UTF8.self)
    let detail=CodexQuestion(title:"Which test should run?",options:["Fast","Full"])
    require(QuestionTracker.parse(arguments)==detail &&
            QuestionTracker.parse(["questions":[["question":"Which test should run?","options":[["label":"Fast"],["label":"Full"]]]]])==detail,
            "parse the two structured Codex question formats")
    require(QuestionTracker.parse(["questions":[ask,ask]])==nil &&
            QuestionTracker.parse(["questions":[["title":"Secret?","isSecret":true]]])==nil &&
            QuestionTracker.parse(["questions":[["title":"Select","options":["A","A"]]]])==nil &&
            QuestionTracker.parse(["questions":[["title":"Select","multiSelect":true]]])==nil &&
            QuestionTracker.parse(["questions":[["title":String(repeating:"A",count:1025)]]])==nil,
            "ambiguous, multi-part, sensitive and oversized questions are navigation only")
    var tracking=QuestionTracker()
    let request:JSON=["type":"function_call","name":"request_user_input_async","call_id":"qa","arguments":arguments]
    tracking.consume(request)
    tracking.consume(["type":"function_call_output","call_id":"qa","output":["accepted":true]])
    require(tracking.single==detail,"accepted async call keeps its pending question")
    var job=Job(id:"fixture",agent:.openAI,title:"Task",start:Date(),isCodex:true,threadID:id,questionID:"qa")
    job.codexQuestion=tracking.single
    let initial=Attention.question(job,"qa")
    require(initial.inlineQuestion==detail && Attention.question(job,"other").inlineQuestion==nil,
            "only the requested call can expose a reply editor")
    tracking.consume(["type":"function_call","name":"request_user_input","call_id":"other","arguments":arguments])
    job.codexQuestion=tracking.single
    require(tracking.single==nil && Attention.question(job,"qa") != initial,
            "concurrent questions invalidate the old gesture")
    tracking.consume(["type":"function_call_output","call_id":"other","output":JSON()])
    require(tracking.single==detail,"a single surviving request regains its details")
    tracking.consume(["type":"function_call_output","call_id":"qa","output":JSON()])
    require(tracking.single==nil && tracking.pending.isEmpty,"resolved requests release their question")
    require(CodexAnswerForm.route("codex://threads/"+id.uuidString,matches:id) &&
            CodexAnswerForm.route("app://-/local/"+id.uuidString,matches:id) &&
            !CodexAnswerForm.route("codex://threads/"+UUID().uuidString,matches:id) &&
            !CodexAnswerForm.route("https://example.invalid/"+id.uuidString,matches:id) &&
            !CodexAnswerForm.route("codex://threads/"+id.uuidString+"?thread=x",matches:id),
            "only an exact local thread identity can bind a form")
    require(CodexAnswerForm.validAnswer("用方案一") && !CodexAnswerForm.validAnswer(" \n ") &&
            !CodexAnswerForm.validAnswer("invisible\u{0}") &&
            !CodexAnswerForm.validAnswer(String(repeating:"a",count:4097)),
            "only bounded explicit nonempty answers are eligible")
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
require(GeminiMode.isExitButton("Exit Antigravity") && GeminiMode.isExitButton("退出 Antigravity") && GeminiMode.isExitButton("關閉 Antigravity"),
        "GeminiMode recognizes localized Exit Antigravity controls")
require(!GeminiMode.isExitButton("Toggle Antigravity") && !GeminiMode.isExitButton("开启/关闭 Antigravity") && !GeminiMode.isExitButton("Antigravity"),
        "GeminiMode never mistakes the entry switcher for Antigravity active state")
require(GeminiMode.isLocalWebView(URL(string:"http://127.0.0.1:9897/c/123")) &&
        GeminiMode.isLocalWebView(URL(string:"http://localhost:27182/")) &&
        !GeminiMode.isLocalWebView(URL(string:"https://gemini.google.com/app")),
        "GeminiMode restricts CodeMode webview detection to local Jetski origins")
require(GeminiMode.resolve(exitButton:true,chatComposer:true,localWebView:false,menuChecked:false) &&
        GeminiMode.resolve(exitButton:false,chatComposer:false,localWebView:true,menuChecked:false) &&
        !GeminiMode.resolve(exitButton:false,chatComposer:true,localWebView:true,menuChecked:false) &&
        !GeminiMode.resolve(exitButton:false,chatComposer:false,localWebView:false,menuChecked:false) &&
        GeminiMode.resolve(windowTitle:"Antigravity",exitButton:false,chatComposer:false,localWebView:false,menuChecked:false) &&
        GeminiMode.resolve(exitButton:false,chatComposer:false,localWebView:false,menuChecked:true),
        "GeminiMode resolves Antigravity vs Gemini Chat cleanly even with hidden webviews")
require(!GeminiMode.isChatComposerButton("Toggle Antigravity") && !GeminiMode.isChatComposerButton("开启/关闭 Antigravity") &&
        GeminiMode.isChatComposerButton("发送") && GeminiMode.isChatComposerButton("Send"),
        "persistent toggle toolbar button never suppresses Antigravity webview detection")

// Phase 2 tests: Codex refresh policy, CLI-only rollout fallback, multi-path binary discovery, Antigravity local RPC & cache
do {
    let baseTime=Date()
    let resetAt=baseTime.addingTimeInterval(600)
    let codexQ=Quota(primary:WindowLimit(left:40,reset:resetAt,minutes:300),
                     week:WindowLimit(left:82,reset:baseTime.addingTimeInterval(86400*4),minutes:10080),
                     date:baseTime,plan:"Plus",live:true)
    var policy=CodexRefreshPolicy()
    require(policy.nextResetTrigger(for:codexQ,now:baseTime)==resetAt.addingTimeInterval(30),
            "CodexRefreshPolicy schedules reset boundary wake-up at resetsAt + 30s")
    require(policy.adaptiveCooldown(active:true,burnPerMin:nil,foregroundOrDesk:false,nearReset:false)==180 &&
            policy.adaptiveCooldown(active:false,burnPerMin:25_000,foregroundOrDesk:false,nearReset:false)==180 &&
            policy.adaptiveCooldown(active:false,burnPerMin:nil,foregroundOrDesk:true,nearReset:false)==600 &&
            policy.adaptiveCooldown(active:false,burnPerMin:nil,foregroundOrDesk:false,nearReset:false)==1800,
            "CodexRefreshPolicy adapts polling cadence to active burn rate and visibility")
    policy.markStarted(for:codexQ,now:resetAt.addingTimeInterval(30))
    require(policy.nextResetTrigger(for:codexQ,now:resetAt.addingTimeInterval(35))==resetAt.addingTimeInterval(90),
            "CodexRefreshPolicy schedules one retry at resetsAt + 90s when quota stays stale")
    policy.markStarted(for:codexQ,now:resetAt.addingTimeInterval(90))
    let primaryOnly=Quota(primary:codexQ.primary,week:nil,date:baseTime,plan:"Plus",live:true)
    require(policy.nextResetTrigger(for:primaryOnly,now:resetAt.addingTimeInterval(95))==nil &&
            policy.nextResetTrigger(for:codexQ,now:resetAt.addingTimeInterval(95))==codexQ.week?.reset.addingTimeInterval(30),
            "CodexRefreshPolicy caps reset-boundary retries at two attempts and advances to weekly reset")
    policy.markCompleted(success:false);policy.markCompleted(success:false)
    require(policy.adaptiveCooldown(active:true,burnPerMin:nil,foregroundOrDesk:true,nearReset:true)==180,
            "CodexRefreshPolicy applies bounded failure backoff")
    policy.markCompleted(success:false)
    require(policy.adaptiveCooldown(active:true,burnPerMin:nil,foregroundOrDesk:true,nearReset:true)==540,
            "CodexRefreshPolicy backs off exponentially on repeated RPC failures")
    policy.markCompleted(success:true)
    require(policy.failures==0,"CodexRefreshPolicy resets failure backoff on success")

    let tmpCodex=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/.codex-cli-"+UUID().uuidString)
    defer {try? fm.removeItem(at:tmpCodex)}
    let rollout=tmpCodex.appendingPathComponent(".codex/sessions/2026/12/31/rollout-cli.jsonl")
    try! fm.createDirectory(at:rollout.deletingLastPathComponent(),withIntermediateDirectories:true)
    let rolloutLine:JSON=[
        "timestamp":baseTime.timeIntervalSince1970,
        "type":"event_msg",
        "payload":["type":"token_count","rate_limits":[
            "primary":["used_percent":25,"window_minutes":300,"resets_at":Int(resetAt.timeIntervalSince1970)],
            "secondary":["used_percent":12,"window_minutes":10080,"resets_at":Int(baseTime.addingTimeInterval(86400*4).timeIntervalSince1970)]
        ]]
    ]
    try! (JSONSerialization.data(withJSONObject:rolloutLine)+Data([10])).write(to:rollout)
    let cliReader=CodexReader(base:tmpCodex.appendingPathComponent(".codex").path)
    let cliQuota=cliReader.update()
    require(cliQuota?.first?.left==75 && cliQuota?.second?.left==88,
            "CodexReader falls back to recent CLI rollouts with unscoped rate_limits when SQLite is absent")

    let nvmCodex=tmpCodex.appendingPathComponent(".nvm/versions/node/v22.14.0/bin/codex")
    try! fm.createDirectory(at:nvmCodex.deletingLastPathComponent(),withIntermediateDirectories:true)
    try! Data("#!/bin/sh\n".utf8).write(to:nvmCodex)
    try! fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:nvmCodex.path)
    require(LiveQuery.binaryPath(home:tmpCodex.path,appRoots:[],workspaceURLs:[])==nvmCodex.path,
            "LiveQuery discovers codex binary across nvm and CLI paths")

    let psSample="""
      101 /usr/sbin/syslogd
      4242 /Applications/Gemini.app/Contents/Helpers/language_server_macos_arm --app_data_dir antigravity --csrf_token=tok-abc-123 --server_port 51234
      4243 /Applications/Antigravity.app/Contents/Resources/bin/language_server --app_data_dir antigravity --csrf_token=tok-standalone-456 --server_port 51236
      5555 /Applications/Windsurf.app/Contents/Resources/language_server_macos_arm --csrf_token=other
    """
    let parsedServers=AntigravityUsage.parseServerProcesses(psSample)
    require(parsedServers.count==2 && parsedServers[0].pid==4242 && parsedServers[0].csrfToken=="tok-abc-123" && parsedServers[0].hintPort==51234 &&
            parsedServers[1].pid==4243 && parsedServers[1].csrfToken=="tok-standalone-456" && parsedServers[1].hintPort==51236,
            "AntigravityUsage discovers both Gemini-embedded and standalone Antigravity.app local language servers")
    require(Agent.find("com.openai.chat") == .openAI &&
            Agent.find("com.google.antigravity-ide") == .antigravity &&
            Agent.find(nil,name:"Antigravity IDE") == .antigravity &&
            Agent.find(nil,name:"Google Antigravity") == .antigravity,
            "Agent.find recognizes standalone Antigravity variants and ChatGPT macOS bundle IDs")
    let lsofSample="language_ 4242 user 12u IPv4 0x1 0t0 TCP 127.0.0.1:51234 (LISTEN)\nlanguage_ 4242 user 13u IPv4 0x2 0t0 TCP [::1]:51235 (LISTEN)\n"
    require(AntigravityUsage.parseListeningPorts(lsofSample)==[51234,51235],
            "AntigravityUsage parses loopback listening ports from lsof")
    let agTag="59798a28-d106-49ad-9a4c-fea296a54070:JbWBrIA4OtOgy+yPDjARJF7LyTU3zrGZGGOmaAn+dfU="
    let rpcPayload:JSON=[
        "userStatus":[
            "email":"Tester@example.invalid",
            "planStatus":["planInfo":["planName":"Google AI Ultra 20x"]],
            "cascadeModelConfigData":["clientModelConfigs":[
                ["label":"Claude Sonnet","quotaInfo":["remainingFraction":0.05,"resetTime":resetAt.timeIntervalSince1970]],
                ["label":"Gemini 3 Pro","maxTokens":1_048_576,"modelOrAlias":["model":"gemini-3-pro"],"quotaInfo":["remainingFraction":0.78,"resetTime":resetAt.timeIntervalSince1970]],
                ["label":"Gemini 3 Flash","modelOrAlias":["model":"gemini-3-flash"],"quotaInfo":["remainingFraction":0.92,"resetTime":baseTime.addingTimeInterval(86400*3).timeIntervalSince1970]]
            ]]
        ]
    ]
    let rpcQuota=AntigravityUsage.parseServerStatus(rpcPayload,now:baseTime,matching:agTag)
    require(rpcQuota?.first?.left==78 && rpcQuota?.second?.left==92 && rpcQuota?.plan=="Ultra 20×" && rpcQuota?.googleTag==agTag &&
            ModelContextWindow.recordedLimit(for:"gemini-3-pro")==1_048_576,
            "AntigravityUsage parses Connect-RPC GetUserStatus for Gemini pool only, matches Google tag, and caches model context window")
    let suite=UserDefaults(suiteName:"orbit.test.ag.\(UUID().uuidString)")!
    if let rpcQuota {
        AntigravityUsage.cache(rpcQuota,to:suite)
        let restored=AntigravityUsage.cached(from:suite,now:baseTime)
        require(restored?.first?.left==78 && restored?.second?.left==92 && restored?.plan=="Ultra 20×",
                "AntigravityUsage persists and restores fresh quota cache cleanly")
    }

    // Phase 3 tests: in-place permission control classification & safety
    require(PermissionControl.allow.isApprove && PermissionControl.specific.isApprove && PermissionControl.proceed.isApprove &&
            !PermissionControl.deny.isApprove && PermissionControl.deny.isDeny && PermissionControl.cancel.isDeny &&
            PermissionControl.isAlwaysAllow("Always allow") && PermissionControl.isAlwaysAllow("始终允许") &&
            !PermissionControl.isAlwaysAllow("Allow once") && !PermissionControl.isAlwaysAllow("允许一次"),
            "PermissionControl classifies approve/deny actions and avoids treating always-allow as one-time")
    func pair(_ labels:[String],agent:Agent = .claude)->(allow:Int,deny:Int)? {
        PermissionControl.pair(labels.compactMap{PermissionControl.Label([$0],agent:agent,enabled:true,button:true)})
    }
    let extended=["Always allow","允许 30 天","Allow for this session","在此对话中允许","Approve for this session","Allow for this chat"]
    require(extended.allSatisfy{pair([$0,"Deny"])==nil} && pair(["Always allow","Deny","Allow once"])?.allow==2,
            "persistent, chat and session permissions are never selected as one-time approvals")
    require(pair(["Approve once","Deny","Deny"])==nil && pair(["Allow","Allow once","Deny"])==nil &&
            pair(["Approval options","Deny"],agent:.openAI)==nil &&
            pair(["Confirm this action","Continue","Cancel"],agent:.gemini)==nil,
            "ambiguous or generic permission controls require review in the client")
    require(PermissionControl.Label(["Allow","Always allow"],agent:.claude,enabled:true,button:true)?.once==false &&
            PermissionControl.Label(["Allow once"],agent:.claude,enabled:nil,button:true)?.once==false &&
            PermissionControl.Label(["Allow once"],agent:.claude,enabled:true,button:false)?.once==false &&
            PermissionControl.Label(["Allow once"],agent:.claude,enabled:false,button:true)==nil,
            "conflicting title and help, disabled or unverifiable AX buttons are not pressable")
    require(pair(["允许一次","拒绝"])?.deny==1 && pair(["Allow once","Deny"])?.allow==0 &&
            pair(["Yes, proceed","No, and tell Codex what to do differently"],agent:.openAI)?.allow==0,
            "strict sibling permission pairs support Chinese, English and Codex")
    let fakeAX=AXUIElementCreateApplication(getpid())
    let noInline=PermissionRequest(agent:.claude,pid:getpid(),window:fakeAX,control:fakeAX,link:nil,title:"")
    let withInline=PermissionRequest(agent:.claude,pid:getpid(),window:fakeAX,control:fakeAX,link:nil,title:"Run build",
                                     allowControl:fakeAX,denyControl:fakeAX)
    let partial=PermissionRequest(agent:.claude,pid:getpid(),window:fakeAX,control:fakeAX,link:nil,title:"Run build",allowControl:fakeAX)
    require(!noInline.canActInPlace && withInline.canActInPlace && !partial.canActInPlace && partial != withInline,
            "PermissionRequest reports in-place action capability only when verified controls exist")
    require(!PermissionScan.isLiveDecision(withInline,approve:true) && !PermissionScan.isLiveDecision(withInline,approve:false),
            "an unverified AX request cannot dispatch either decision")
}


