import Foundation

enum DeepStatementTests {
    static func run() {
        let root = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/.statement-" + UUID().uuidString)
        try! fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        func file(_ name:String,_ text:String) -> URL {
            let url = root.appendingPathComponent(name)
            try! Data(text.utf8).write(to:url)
            return url
        }
        let current = "user_id,start_time_iso,end_time_iso,model,api_key_name,api_key,type,price,amount"
        let period = "demo,2025-12-01T00:00:00+08:00,2025-12-02T00:00:00+08:00,deepseek-chat,"
        let first = period + "\"team, \"\"private\"\"\",synthetic-only,input_cache_hit_tokens,0.01,80"
        let daily = [current, first, first,
                     period + "team,synthetic-only,input_cache_miss_tokens,0.02,20",
                     period + "team,synthetic-only,output_tokens,0.03,5",
                     period + "team,synthetic-only,request_count,,999",
                     period + "team,synthetic-only,function_call,4.2,100",
                     period + "\"other\naccount\",other-secret,input_cache_hit_tokens,0.012,5.000"
        ].joined(separator:"\r\n")
        let bill=file("amount-2025-12-01_2025-12-02.csv","\u{FEFF}" + daily)
        let cost=file("cost-2025-12-01_2025-12-02.csv","user_id,utc_date,cost\na,2025-12-01,0.5")
        let rows=DeepStatement.parse(bill)
        precondition(rows.count==1 && rows[0].id=="statement:d:2025-12-01")
        let row=rows[0]
        precondition(row.input==105 && row.hit==85 && row.miss==20 && row.output==5 && row.total==110)
        precondition(row.model==nil && Calendar.current.component(.hour, from:row.date)==0)
        let safe=String(decoding:try! JSONEncoder().encode(rows),as:UTF8.self)
        precondition(!safe.contains("secret") && !safe.contains("private") && !safe.contains("synthetic"))
        precondition(DeepStatement.parse(cost).isEmpty)
        let legacy = "utc_date,model,api_key_name,type,amount,price\n2025-12-02,test,K,input_cache_miss_tokens,888,0.01\n"
        let older=file("amount-2025-12.csv",legacy)
        let legacyRows = DeepStatement.parse(older)
        precondition(legacyRows.count==1 && legacyRows[0].hit==0 && legacyRows[0].miss==888)
        let hour=period.replacingOccurrences(of:"02T00:",with:"01T01:")
        let item=hour + "team,key,input_cache_miss_tokens,0.123,123"
        let next="demo,2025-12-01T01:00:00+08:00,2025-12-01T02:00:00+08:00,deepseek-chat,team,key,output_tokens,0.1,50"
        let hourly = DeepStatement.parse(file("hours.csv",current+"\n"+item+"\n"+next))
        precondition(hourly.count==2 && hourly[0].id=="statement:h:2025-12-01:00" && hourly[1].total==50)
        precondition(hourly[0].date==unix("2025-11-30T16:00:00Z") && hourly[0].miss==123)
        precondition(DeepStatement.parse(file("mixed.csv",daily+"\n"+item)) == rows)
        for malformed in [legacy.replacingOccurrences(of:"888",with:"-3"),
                          legacy.replacingOccurrences(of:"888",with:"4.4"),
                          legacy.replacingOccurrences(of:"2025-12-02",with:"2025-02-31"),
                          legacy+"truncated", legacy+"\"unterminated"] {
            precondition(DeepStatement.parse(file("bad.csv",malformed)).isEmpty)
        }
        let link=root.appendingPathComponent("link.csv")
        try! fm.createSymbolicLink(at:link,withDestinationURL:bill)
        precondition(DeepStatement.parse(link).isEmpty)
        func archive(_ name: String,_ sources: [URL], stored:Bool=false) -> URL {
            let target = root.appendingPathComponent(name)
            let zip = Process()
            zip.currentDirectoryURL=root
            zip.executableURL=URL(fileURLWithPath:"/usr/bin/zip")
            zip.arguments=["-q",stored ? "-0":"-9","-y",name] + sources.map(\.lastPathComponent)
            zip.environment=["LANG":"C"]
            try! zip.run()
            zip.waitUntilExit()
            precondition(zip.terminationStatus==0)
            return target
        }
        let compressed = archive("usage_data_2025-12.zip",[bill,cost])
        precondition(DeepStatement.parse(compressed)==rows)
        precondition(DeepStatement.parse(archive("stored.zip",[bill],stored:true))==rows)
        precondition(DeepStatement.parse(archive("duplicate.zip",[bill,older])).isEmpty)
        precondition(DeepStatement.parse(archive("only-cost.zip",[cost])).isEmpty)
        let zipLink=root.appendingPathComponent("amount-link.csv")
        try! fm.createSymbolicLink(at:zipLink,withDestinationURL:bill)
        precondition(DeepStatement.parse(archive("link.zip",[zipLink])).isEmpty)
        var damaged = try! Data(contentsOf:compressed)
        let header=damaged.range(of:Data([80,75,1,2]))!.lowerBound
        damaged[header+16] ^= 0xff // Corrupt the expected CRC.
        try! damaged.write(to:compressed)
        precondition(DeepStatement.parse(compressed).isEmpty)
        damaged[header+16] ^= 0xff
        damaged[header+27] = 0xff // Declared size exceeds the allocation limit.
        try! damaged.write(to:compressed)
        precondition(DeepStatement.parse(compressed).isEmpty)
        precondition(DeepStatement.parse(file("broken.zip","garbage")).isEmpty)
        print("PASS offline DeepSeek ZIP and CSV, daily/hourly totals, privacy, quoting, CRC, size and symlink checks")
    }
}
