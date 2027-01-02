import Foundation

func guardTests(_ check:(Bool,String)->Void) {
    typealias Mark=OutputWindow.Mark
    let suite="local.orbit.guard-fixture."+UUID().uuidString
    let isolated=UserDefaults(suiteName:suite)!
    defer {isolated.removePersistentDomain(forName:suite)}
    let rules=UsageGuard(store:isolated),monitor=OutputMonitor()
    defer {monitor.stop()}
    rules.connect(monitor)
    let native=ServiceCard.native(.openAI),other=ServiceCard.provider(.kimi)
    var alerts=[UsageGuard.Alert]()
    rules.onAlert={alerts.append($0)}
    let base=Date().addingTimeInterval(10)
    func t(_ n:Int)->Date {base.addingTimeInterval(Double(n))}
    func post(_ n:Int,_ samples:[Mark]) {monitor.previewActivity(samples,now:t(n))}
    func row(_ n:Int,_ id:String,_ total:Int,_ turn:String?=nil)->Mark {
        Mark(source:native.signal,id:id,at:t(n),count:0,total:total,turnID:turn)
    }
    check(!rules.hasActivityRules && monitor.activity==nil && rules[.quota].enabled && rules[.quota].threshold==10,
          "Default guards retain only low five-hour quota without an output subscription")
    rules.quota(native,left:4,reset:t(0),at:t(0),now:t(0))
    rules.quota(native,left:3,reset:t(9000),at:t(-20),now:t(0))
    rules.quota(native,left:3,reset:t(9000),at:t(0),now:t(400))
    rules.quota(native,left:3,reset:t(9000),at:t(2),now:t(1))
    check(alerts.isEmpty,"Expired, pre-launch, stale and future quota reports are silent")
    func quota(_ seconds:Int,_ left:Int,_ card:ServiceCard,_ reset:Date?) {
        rules.quota(card,left:left,reset:reset,at:t(seconds),now:t(seconds))
    }
    quota(5,10,native,t(9000))
    quota(6,0,native,t(9000))
    quota(6,3,other,nil)
    check(alerts.map(\.value)==[10,3],"An unreported reset is allowed and each service has an independent cooldown")
    quota(910,6,native,t(9000))
    quota(915,0,native,t(9000))
    quota(920,2,other,nil)
    quota(930,40,other,nil)
    quota(931,4,other,nil)
    quota(1820,0,native,t(9000))
    check(alerts.map(\.value)==[10,3,0,4],"A known quota window warns low and empty once, an unknown window rearms after recovery")
    let reopened=UsageGuard(store:isolated)
    reopened.onAlert={alerts.append($0)}
    reopened.quota(native,left:0,reset:t(9000),at:t(2000),now:t(2000))
    check(alerts.count==4,"Quota deduplication survives reopening with the same reset")
    rules[.quota].enabled=false
    quota(2200,0,native,t(15_000))
    check(alerts.count==4,"Disabling five-hour warnings does not emit a pending alert")
    alerts=[]
    rules[.spike]=UsageGuard.Setting(enabled:true,threshold:100,cooldown:1)
    rules[.context]=UsageGuard.Setting(enabled:true,threshold:90,cooldown:2)
    rules[.context].threshold=101
    check(monitor.activity != nil && monitor.collectTurns && UsageGuard(store:isolated)[.context].threshold==90 &&
          !UsageGuard(store:isolated)[.quota].enabled,"Guard settings persist locally and reject out-of-range edits")
    monitor.seedContext(.init(provider:.kimi,id:"sample",start:nil,at:Date(),state:.done,contextUsed:95,contextLimit:100))
    var old=row(0,"old",500)
    old.originalDate=t(-20)
    post(0,[old,row(-20,"past",1000),row(3,"future",1000)])
    check(alerts.isEmpty,"Context seeding, old flushes and invalid rate timestamps never trigger alerts")
    post(1,[row(1,"a",40,"turn1"),row(1,"b",60,"turn2"),row(1,"a",40,"turn1")])
    post(2,[row(2,"a",50,"turn1")])
    check(alerts.isEmpty,"Separate turns, duplicate reports and streamed snapshots do not inflate a spike")
    post(3,[row(3,"c",50,"turn1"),row(3,"new",300),
            Mark(source:other.signal,id:"turn:k",at:t(3),count:0,total:120)])
    check(alerts.map(\.value)==[100,120] && alerts.map(\.service)==[native,other],
          "A spike combines accepted deltas from one turn and falls back to one measured request")
    post(4,[Mark(source:native.signal,id:"bad",at:t(4),count:0,total:500,capacity:1000,contextOnly:true),
            Mark(source:native.signal,id:"ctx",at:t(4),count:0,contextUsed:900,capacity:1000,contextOnly:true)])
    post(5,[Mark(source:native.signal,id:"ctx",at:t(5),count:0,contextUsed:950,capacity:1000,contextOnly:true)])
    check(alerts.map(\.rule)==[.spike,.spike,.context] && alerts.last?.value==90,
          "Only paired context reports can trigger a threshold with its own cooldown")
    post(65,[row(65,"d",50,"turn1"),row(65,"unrelated",101)])
    check(alerts.last?.value==101 && alerts.count==4,"A long turn cannot emit the same spike twice after cooldown")
    rules[.spike].enabled=false
    rules[.context].enabled=false
    rules[.burn]=UsageGuard.Setting(enabled:true,threshold:100,cooldown:1,duration:1)
    alerts=[]
    post(200,[row(200,"1",100)])
    post(250,[row(250,"2",100)])
    check(alerts.isEmpty,"Short token bursts never satisfy the requested sustained duration")
    post(260,[])
    post(270,[row(270,"3",120)])
    post(310,[])
    check(alerts.count==1 && alerts.first?.rule == .burn && alerts.first?.value==100,
          "Sustained burn uses measured 60-second sums and existing expiry events")
    post(331,[row(331,"4",140)])
    post(372,[row(372,"5",140)])
    check(alerts.count==1,"A coalesced expiry and new burst reset the high-rate duration")
    post(391,[])
    check(alerts.count==2 && alerts.last?.value==140,"A second uninterrupted burn can alert after cooldown")
    rules[.burn].enabled=false
    check(monitor.activity==nil && !monitor.collectTurns && !rules.hasActivityRules,"Disabling the last live rule removes its callback")
    let home=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/.guard-"+UUID().uuidString)
    defer {try? fm.removeItem(at:home)}
    do {
        let file=home.appendingPathComponent(".codex/sessions/rollout-guard.jsonl")
        try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        let stream=OutputTail(home:home,agents:[.openAI],deep:false,since:t(0))
        stream.collectTurns=true
        var bytes=Data()
        for (i,kind) in ["task_started","token_count","token_count","task_complete","token_count"].enumerated() {
            let item:JSON=["timestamp":t(i+1).timeIntervalSince1970,"type":"event_msg","payload":[
                "type":kind,"turn_id":"test","info":["last_token_usage":["input_tokens":60,"output_tokens":5]]]]
            bytes.append(try JSONSerialization.data(withJSONObject:item))
            bytes.append(10)
        }
        try bytes.write(to:file)
        let marks=stream.read([file.path],now:t(6))
        check(marks.map(\.turnID)==["test","test",nil] && stream.read([file.path],now:t(6)).isEmpty,
              "Live Codex tail carries verified turn boundaries and no duplicate file notifications")
    } catch {check(false,"Could not create guard fixture")}
}
