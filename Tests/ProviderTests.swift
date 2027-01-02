import Foundation
import SQLite3

@main
struct ProviderTests {
    // Build 24's platform rows coexist with manual bills and relay data.
    // Seed the old schema directly so shipping code only needs read access.
    static func checkLegacy(_ storage:DeepStorage)throws {
        let fresh=try storage.platformHistory()
        precondition(fresh==nil)
        var db:OpaquePointer?
        precondition(sqlite3_open_v2(storage.path.path,&db,SQLITE_OPEN_READWRITE,nil)==SQLITE_OK)
        let sql="""
        CREATE TABLE cloudSync(slot INTEGER PRIMARY KEY CHECK(slot=1), account TEXT NOT NULL, newest REAL NOT NULL, before INTEGER NOT NULL);
        CREATE TABLE cloudDays(day INTEGER PRIMARY KEY, total INTEGER NOT NULL, input INTEGER, output INTEGER, hit INTEGER, miss INTEGER);
        INSERT INTO cloudSync VALUES(1,'0123456789abcdef0123456789abcdef',780000000,0);
        INSERT INTO cloudDays VALUES(20250330,240,200,40,100,100);
        INSERT INTO cloudDays VALUES(20250331,1400,1300,100,1100,200);
        """
        precondition(sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK)
        sqlite3_close(db)
        let original=try Data(contentsOf:storage.path)
        let snapshot=try storage.platformHistory()!
        let reopened=try DeepStorage(path:storage.path).platformHistory()!
        let contents=try Data(contentsOf:storage.path)
        let cal=Calendar(identifier:.gregorian)
        let date=cal.date(from:DateComponents(year:2025,month:3,day:31))!
        precondition(snapshot.rows.count==2 && snapshot.rows.last?.date==date)
        precondition(snapshot.rows==reopened.rows && snapshot.newest==Date(timeIntervalSinceReferenceDate:780000000))
        precondition(original==contents)
        let days=ProviderEvent.buckets(snapshot.rows)
        let day=Int(date.timeIntervalSince1970)
        let duplicate=[day:ProviderBucket(tokens:1200)]
        let outside=[day:ProviderBucket(tokens:100,input:80,output:20,cache:CacheSample(hit:40,miss:40))]
        let combined=ProviderHub.combine(harness:duplicate,requests:duplicate,statement:duplicate,cloud:days,external:outside)
        let pending=ProviderHub.combine(harness:duplicate,requests:duplicate,statement:[:],cloud:[day:ProviderBucket(tokens:900)],external:[:])
        precondition(pending[day]?.tokens==1200)
        let distinct=ProviderHub.combine(harness:duplicate,requests:[day+3600:ProviderBucket(tokens:900)],statement:[:],cloud:[:],external:[:])
        precondition(distinct.values.reduce(0){$0+$1.tokens}==2100)
        let data=combined.values.reduce(ProviderBucket(),+)
        precondition(data.tokens==1740 && data.cache.hit==1240 && data.cache.miss==340)
        let dashboard=TokenBook().series(.all,now:Date(),providers:[.deepseek:combined],selected:.deepseek)
        precondition(dashboard.providers[.deepseek]?.tokens==1740 && dashboard.count(nil)==1740)
        print("PASS read-only DeepSeek platform history across restarts, local/API overlap, cache and time zones")
    }

    static func main() throws {
        func verify(_ ok:Bool,_ what:String) {precondition(ok,what);print("PASS",what)}
        usageReviewTests(verify)
        nativeFactsTests(verify)
        localFactsTests(verify)
        PlanFetchTests.run()
        LocalUsageTests.run()
        ServiceInventoryTests.run()
        CodeTurnsTests.run()
        DatabaseTurnsTests.run()
        ProviderWindowTests.run()
        ProviderJournalTests.run()
        TaskPortTests.run()
        ProviderCompletionTests.run()
        DeepTests.run()
        DeepStatementTests.run()
        let now=Date(),t=Int(now.timeIntervalSince1970)
        let first = #"{"id":"private-id","created":\#(t),"choices":[{"content":"private-text"}],"usage":{"prompt_tokens":100,"completion_tokens":12,"prompt_cache_hit_tokens":90,"prompt_cache_miss_tokens":10}}"#
        let second = #"{"id":"next","created":\#(t),"usage":{"prompt_tokens":900,"completion_tokens":100,"prompt_cache_hit_tokens":0,"prompt_cache_miss_tokens":900}}"#
        let third = #"{"id":"unknown","created":\#(t),"usage":{"prompt_tokens":400,"completion_tokens":10}}"#
        let batch=DeepLedger.parseFile(Data((first+"\n"+second+"\n"+third+"\n"+first).utf8))
        var log=DeepLedger()
        for row in batch {_=log.insert(row)}
        precondition(log.rows.count==3)
        let encoded=try JSONEncoder().encode(Array(log.rows.values))
        precondition(!String(decoding:encoded,as:UTF8.self).contains("private"))
        let folder=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/.storage-"+UUID().uuidString)
        defer {try? fm.removeItem(at:folder)}
        let storage=DeepStorage(path:folder.appendingPathComponent("test.sqlite"))
        try storage.save(batch)
        try storage.save(batch)
        let daily=ProviderEvent(id:"statement:d:2027-01-01",date:now,total:222,input:200,output:22,hit:120,miss:80)
        try storage.save([daily],statement:true)
        try checkLegacy(storage)
        let (stored,bill)=try storage.read()
        precondition(stored.rows.count==3 && bill.count==1 && stored.hours==log.hours)
        let chart=TokenBook().series(.today,now:now,providers:[.deepseek:ProviderEvent.buckets(bill)])
        precondition(chart.count(nil)==222 && chart.dailyOnly==222 && chart.values.reduce(0,+)==0)
        try storage.save([],clear:true)
        let cleared=try storage.read()
        let unlinked=try storage.platformHistory()
        precondition(cleared.0.rows.isEmpty && cleared.1.isEmpty && unlinked==nil)
        let data=log.hours.values.reduce(ProviderBucket(),+)
        precondition(data.tokens==1522 && data.cache.rate==9 && data.measured==2 && data.requests==3)
        precondition(DeepLedger.parseFile(Data(("["+first+","+second+"]").utf8)).count==2)
        precondition(DeepLedger.parseFile(Data("{}".utf8)).isEmpty)
        let prior=now.addingTimeInterval(-12*86400)
        let old=ProviderEvent(id:"old",date:prior,total:500,input:400,output:100,hit:200,miss:200)
        let histories:ProviderHistory=[.deepseek:log.hours,.grok:ProviderEvent.buckets([old,old])]
        var book=TokenBook()
        let hour=Int(Calendar.current.dateInterval(of:.hour,for:now)!.start.timeIntervalSince1970)
        book.hours[.openAI]=[hour:2]
        let overall=book.series(.all,now:now,providers:histories)
        let here=book.series(.today,now:now,providers:histories,selected:.deepseek)
        precondition(overall.count(nil)==2024 && overall.values.reduce(0,+)==2024)
        let rows=[hour:ProviderBucket(tokens:120),hour-86400:ProviderBucket(tokens:70)]
        let today=Int(Calendar.current.startOfDay(for:now).timeIntervalSince1970)
        let dailySummary=ProviderBucket.cover(rows,with:[today:ProviderBucket(tokens:220,dailyTokens:220)])
        precondition(dailySummary.values.reduce(0){$0+$1.tokens}==290 && dailySummary[today]?.dailyTokens==220)
        precondition(ProviderBucket.cover(rows,with:[hour:ProviderBucket(tokens:100)])==rows)
        precondition(ProviderBucket.cover(rows,with:[hour:ProviderBucket(tokens:155)])[hour]?.tokens==155)
        precondition(here.values.reduce(0,+)==1522 && here.cache.rate==9 && here.count(nil)==1524)
        precondition(book.series(.week,now:now,providers:histories,selected:.grok).providers[.grok]==nil)
        precondition(book.series(.all,agent:.openAI,now:now,providers:histories).values.reduce(0,+)==2)
        precondition(CacheSample().rate==nil && CacheSample(hit:0,miss:100).rate==0)
        precondition(!ProviderEvent(id:"invalid",date:now,total:1,input:1,hit:100,miss:0).usable)
        let web:JSON=["provider":"qwen","windows":[["minutes":300,"usedPercent":35.2,"reset":(t+3600)*1000],["minutes":10080,"usedPercent":77]]]
        let value=try PlanPage.parse(web,id:.qwen,now:now)
        precondition(value.windows.count==2 && value.windows[0].remaining=="65%" && value.windows[1].reset==nil)
        precondition((try? PlanPage.parse(web,id:.grok))==nil)
        precondition((try? PlanPage.parse(["provider":"grok","windows":[["minutes":300,"usedPercent":true]]],id:.grok))==nil)
        precondition((try? PlanPage.parse(["provider":"grok","windows":[["minutes":300,"usedPercent":112]]],id:.grok))==nil)
        let pair:JSON=["minutes":0,"used":3,"total":15,"unit":"requests","usedPercent":20]
        let sample=try PlanPage.parse(["provider":"kimi","windows":[pair]],id:.kimi)
        precondition(sample.windows.first?.used==3 && sample.windows.first?.total==15 && sample.windows.first?.remaining=="80%")
        for field in [["total":0],["used":true],["unit":"other"],["usedPercent":40],["minutes":false]] as [JSON] {
            let bad=pair.merging(field,uniquingKeysWith:{_,v in v})
            precondition((try? PlanPage.parse(["provider":"kimi","windows":[bad]],id:.kimi))==nil)
        }
        print("PASS DeepSeek imports, ID privacy and deduplication, weighted cache, provider filtering, browser validation")
    }
}
