import Foundation

// Compile with Sources/RankingStore.swift only. Real requests are opt-in.
@main struct RankingTests {
    static func main() throws {
        let query=RankingQuery(field:.overall,filtered:false,preference:true)
        let open=RankingQuery(field:.overall,filtered:true,preference:true)
        let epoch=RankingQuery(field:.overall,filtered:false)
        let coding=RankingQuery(field:.coding,filtered:false)
        let chat=RankingQuery(field:.coding,filtered:false,preference:true)
        var checks=0
        func check(_ condition:Bool,_ message:String) {
            guard condition else {print("FAIL",message);exit(1)}
            checks+=1
            print("PASS",message)
        }
        func entry(_ rank:Int,_ license:String="MIT",_ published:String="2026-01-01",_ name:String="Example")->[String:Any] {
            ["row":["model_name":name,"organization":"Example","license":license,"rank":Double(rank),
                    "category":"overall","leaderboard_publish_date":published,"rating":1451.25,"rating_lower":1435,
                    "rating_upper":1467,"vote_count":425.0],"truncated_cells":[]]
        }
        func packed(_ rows:[[String:Any]],_ partial:Bool=false,total:Int?=nil)->Data {
            try! JSONSerialization.data(withJSONObject:["partial":partial,"rows":rows,"num_rows_total":total ?? rows.count])
        }
        let data=packed([entry(1,"Proprietary"),entry(2)])
        func parse(_ data:Data)->RankingSnapshot? {RankingSnapshot(data,query:query,checked:Date())}
        check(parse(data)?.entries.count==2 && parse(data)?.entries.last?.score==1451.25,"official rating shape")
        check(parse(packed([entry(1)],true))==nil && parse(packed([]))==nil,"partial and empty payloads cannot replace cache")
        check(parse(packed([entry(2),entry(1)]))==nil && parse(packed([entry(1),entry(1)]))==nil,"out of order or duplicate ranks")
        check(parse(packed([entry(1),entry(3)]))==nil && parse(packed([entry(1)],total:5))==nil,"gaps and silent truncation")
        check(RankingSnapshot(packed([entry(2),entry(4)]),query:open,checked:Date())?.entries.last?.rank==4,"preserve rank after upstream filtering")
        check(parse(packed([entry(1),entry(2,"MIT","2026-01-02")]))==nil,"do not mix snapshots")
        check(parse(packed([entry(1,"MIT","2037-01-01")]))==nil && parse(Data(count:130*1024))==nil,"future and oversized data")
        check(parse(packed([entry(1,"MIT","2026-01-01","bad\nname")]))==nil,"invalid labels")
        check(RankingSnapshot(data,query:open,checked:Date())==nil && RankingSnapshot(data,query:RankingQuery(field:.coding,filtered:false),checked:Date())==nil,"scope and domain isolation")
        check(RankingScope.weights.accepts("MiniMax Community License") && !RankingScope.permissive.accepts("MiniMax Community License") &&
              RankingScope.permissive.accepts("Apache-2.0") && !RankingScope.weights.accepts("Other") && !RankingScope.weights.accepts("Proprietary"),
              "distinguish community weights from permissively licensed models")
        check(coding.cacheKey != chat.cacheKey && query.cacheKey != epoch.cacheKey && coding.category=="code" && chat.category=="coding","separate sources and caches")
        let task=packed([["row":["model_name":"A","organization":"Lab","license":"MIT","rank":1,
                      "category":"code","leaderboard_publish_date":"2026-01-01","index_score":1421.12,
                      "index_score_ci_lower":1410,"index_score_ci_upper":1440,"session_count":502],"truncated_cells":[]]])
        check(RankingSnapshot(task,query:coding,checked:Date())?.entries.first?.samples==502 && RankingSnapshot(task,query:chat,checked:Date())==nil,"session index and votes cannot mix")
        let csv=#"""
        Display name,eci,eci_ci_low,eci_ci_high,date,Organization,Model accessibility,Accessibility group
        B,162.37,161,164,2026-01-06,"Lab, Inc.",Open weights (restricted use),Open weights
        "A ""Beta""",162.37,160,163,2026-01-07,Lab,Limited access,Other
        C,170.17,169,172,2026-01-03,Lab,API access,Closed weights
        D,150,,,2026-01-01,,Open weights,Open weights
        """#
        func eci(_ csv:String)->RankingSnapshot? {RankingSnapshot(Data(csv.utf8),query:epoch,checked:Date())}
        let s=eci(csv)
        check(s?.entries.map{$0.rank}==[1,2,2,4] && s?.entries[1].organization=="Lab, Inc." && s?.entries[2].name=="A \"Beta\"","CSV quotes and equal scores")
        check(s?.published==nil && s?.entries.first?.release=="2026-01-03" && s?.entries.first?.samples==nil && s?.entries.last?.low==nil,"model dates, missing bounds and no voting")
        check(eci(csv+",oops")==nil && eci(csv.replacingOccurrences(of:"150,,,",with:"150,140,130,"))==nil && eci(csv+"\"")==nil,"malformed CSV and reversed bounds")
        let folder=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("build/rank31/tests-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:folder)}
        let cache=folder.appendingPathComponent(query.cacheKey)
        try data.write(to:cache)
        let store=RankingStore(folder:folder)
        func wait(_ seconds:Double=2) {
            let deadline=Date().addingTimeInterval(seconds)
            while store.loading && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.03))}
        }
        let scoreCache=folder.appendingPathComponent(epoch.cacheKey)
        let many=(0..<100).map{"\nExample\($0),171,170,175,2026-01-03,Lab,Limited access,Other"}.joined()
        try Data((csv+many).utf8).write(to:scoreCache)
        store.show({})
        wait()
        check(store.query.epoch && store.rows.count==100 && store.position(99)==1,"overall opens on ECI")
        store.select(.overall,.weights)
        check(store.rows.map{$0.name}==["B","D"] && store.position(0)==1,"filter all ECI rows before truncation")
        store.select(.overall,.permissive)
        check(store.rows.isEmpty && store.query.epoch,"no invented ECI license data")
        store.select(.overall,.all,preference:true)
        wait()
        check(!store.loading && !store.failed && store.rows.count==2,"restart uses fresh cache without querying")
        store.pause()
        check(!store.active && store.rows.isEmpty && store.snapshot==nil,"leaving releases cached rows")
        if CommandLine.arguments.contains("--live") {
            try FileManager.default.removeItem(at:cache)
            try FileManager.default.removeItem(at:scoreCache)
            var successful=0
            for field in RankingField.allCases {
                for preference in (field.multiple ? [false,true]:[false]) {
                for scope in [RankingScope.all,RankingScope.weights] {
                    store.select(field,scope,preference:preference)
                    store.show({})
                    wait(42)
                    if let s=store.snapshot,let first=store.rows.first,!store.failed {
                        print(store.query.cacheKey,scope,s.published ?? "ECI",store.rows.count,first.name,first.score)
                        successful+=1
                        if scope == .weights && !store.query.epoch {
                            store.select(field,.permissive)
                            check(store.rows.allSatisfy{RankingScope.permissive.accepts($0.license)} && !store.rows.isEmpty,
                                  "open license filter \(field)")
                        }
                    } else {print("Unavailable",store.query.cacheKey,scope)}
                    store.pause()
                }
                }
            }
            check(successful==(RankingField.allCases.count+2)*2,"all live ranking queries")
        }
    }
}
