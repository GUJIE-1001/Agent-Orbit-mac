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
let gem3=GeminiUsage.parse(["当前用量 已使用 50％ 重置时间：01:08 每周限额 已使用 99% 重置时间：1月5日06:41"],now:nowISO.date(from:"2026-12-30T23:11:00+01:00")!,calendar:cal)
require(gem3?.primary?.reset==nowISO.date(from:"2026-12-31T01:08:00+01:00")! && gem3?.week?.left==1,"Midnight rollover and full-width percent")
let expired=GeminiUsage.parse(["当前用量 已使用 23% 重置时间：05:41 每周限额 已使用 2% 重置时间：1月5日06:41"],now:later,calendar:cal)
require(expired?.primary==nil && expired?.week?.left==98,"expired hourly sample stays expired")
require(GeminiUsage.parse(["当前用量 已使用 101% 重置时间：20:41 每周限额 仍有点数可用"],now:later,calendar:cal)==nil,"Invalid values not exposed")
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

