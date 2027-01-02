import Foundation

// Epoch AI ECI and Arena, both CC BY 4.0. Do not mix scores across sources.
enum RankingField:String,CaseIterable {
    case overall,coding,webdev,hard_prompts,agent,chinese,math,vision
    var multiple:Bool {self == .overall || self == .coding}
}

enum RankingScope:CaseIterable {
    case all,weights,permissive
    // Unknown or ambiguous terms are never assumed to offer weights.
    func accepts(_ name:String)->Bool {
        if self == .all {return true}
        switch name.lowercased() {
        case "mit","apache 2.0","apache-2.0","bsd-2-clause","bsd-3-clause":return true
        case "modified mit","openmdw-1.1","kimi k3 license","kimi k3.1 pro license",
             "tencent-hy-license","tencent-hunyuan-community","qwen-community-1.0",
             "glm-5.4 license","minimax community license","amazon ergo open-weights license",
             "mistral ecosystem open-weight 5","qwen","qianwen license","nvidia open model",
             "nvidia open","gemma","gemma license","deepseek","deepseek license","yi license",
             "llama 4","llama 3.2","llama","llama-3.3","llama 2 community","llama 3.1",
             "llama 3 community","llama 3.1 community","cc-by-nc-sa-4.0","cc-by-nc-4.0",
             "falcon-180b tii license","mistral research","dbrx license","jamba open":
            return self == .weights
        default:return false
        }
    }
}

struct RankingQuery:Hashable {
    let field:RankingField,filtered:Bool,preference:Bool
    init(field:RankingField,filtered:Bool,preference:Bool=false) {
        self.field=field;self.preference=field.multiple && preference
        self.filtered=filtered && (field != .overall || preference)
    }
    var epoch:Bool {field == .overall && !preference}
    var agent:Bool {field == .agent || (field == .coding && !preference)}
    var config:String {
        if agent {return "agent_capability"}
        if field == .vision {return "vision_style_control"}
        return field == .webdev ? "webdev":"text_style_control"
    }
    var category:String {
        if agent && field == .coding {return "code"}
        return config=="text_style_control" ? field.rawValue:"overall"
    }
    var cacheKey:String {
        if epoch {return "eci_scores.csv"}
        let board=field == .coding && agent ? "agent-code":field.rawValue
        return board+(filtered ? "-open":"-all")+".json"
    }
    var source:URL {
        if epoch {return URL(string:"https://epoch.ai/eci?tab=leaderboard")!}
        let path:String
        switch field {
        case .overall:path="chat/text"
        case .coding:path=agent ? "agent/code":"chat/text/coding"
        case .agent:path="agent"
        case .webdev:path="code/webdev"
        case .hard_prompts:path="chat/text/hard-prompts"
        case .chinese,.math:path="chat/text/"+field.rawValue
        case .vision:path="chat/vision"
        }
        return URL(string:"https://arena.ai/leaderboard/"+path)!
    }
    var contentType:String {epoch ? "text/csv":"application/json"}
    var url:URL {
        if epoch {return URL(string:"https://epoch.ai/data/eci_scores.csv")!}
        let clause="\"category\"='\(category)'"+(filtered ? " AND \"license\"<>'Proprietary'":"")
        let encoded=clause.addingPercentEncoding(withAllowedCharacters:.alphanumerics.union(CharacterSet(charactersIn:"_")))!
        return URL(string:"https://datasets-server.huggingface.co/filter?dataset=lmarena-ai%2Fleaderboard-dataset&config=\(config)&split=latest&where=\(encoded)&orderby=%22rank%22%20ASC&length=100")!
    }
}

struct RankingSnapshot {
    struct Entry {
        let name:String,organization:String,license:String
        var rank:Int
        let score:Double,low:Double?,high:Double?,samples:Int?
        var release:String?
        var accessGroup:String?
    }
    private struct Result:Decodable {
        struct Record:Decodable {
            struct Value:Decodable {
                let model_name:String,organization:String,license:String
                let rank:Int,category:String,leaderboard_publish_date:String
                let rating:Double?,rating_lower:Double?,rating_upper:Double?,vote_count:Int?
                let index_score:Double?,index_score_ci_lower:Double?,index_score_ci_upper:Double?,session_count:Int?
            }
            let row:Value,truncated_cells:[String]
        }
        let rows:[Record],partial:Bool,num_rows_total:Int
    }
    let published:String?,checked:Date,entries:[Entry]
    static let maxBytes=128*1024
    private static func valid(_ name:String)->Bool {
        !name.isEmpty && name.utf8.count<=192 && name.rangeOfCharacter(from:.controlCharacters)==nil
    }
    init?(_ data:Data,query:RankingQuery,checked:Date) {
        guard data.count<=Self.maxBytes else {return nil}
        self.checked=checked
        if query.epoch {
            guard let records=Self.eci(data) else {return nil}
            entries=records
            // The CSV contains release dates for individual models, never
            // the date of the benchmark snapshot.
            published=nil
            return
        }
        guard let response=try? JSONDecoder().decode(Result.self,from:data),
              !response.partial,(1...100).contains(response.rows.count),
              response.rows.count==min(100,response.num_rows_total),
              let date=response.rows.first?.row.leaderboard_publish_date,
              date.count==10,let publishedDate=try? Date.ISO8601FormatStyle().parse(date+"T00:00:00Z"),
              publishedDate<=checked.addingTimeInterval(86400) else {return nil}
        var parsed=[Entry]()
        let isAgent=query.agent
        for item in response.rows {
            let row=item.row
            guard item.truncated_cells.isEmpty,row.category==query.category,row.leaderboard_publish_date==date,
                  Self.valid(row.model_name),Self.valid(row.organization),Self.valid(row.license),
                  query.filtered || row.rank==parsed.count+1,
                  !query.filtered || row.license.lowercased() != "proprietary",
                  row.rank > (parsed.last?.rank ?? 0),row.rank<=100_000,
                  let score=isAgent ? row.index_score:row.rating,
                  let low=isAgent ? row.index_score_ci_lower:row.rating_lower,
                  let high=isAgent ? row.index_score_ci_upper:row.rating_upper,
                  (0...10000).contains(low),low<=score,score<=high,high<=10000,
                  let samples=isAgent ? row.session_count:row.vote_count,(1...1_000_000_000).contains(samples)
            else {return nil}
            parsed.append(Entry(name:row.model_name,organization:row.organization,license:row.license,
                                rank:row.rank,score:score,low:low,high:high,samples:samples))
        }
        self.published=date
        self.entries=parsed
    }

    // The ECI export has one model per line, and may quote comma-separated
    // organization names. Reject malformed CSV instead of shifting columns.
    private static func csv(_ line:Substring)->[String]? {
        var fields=[String](),value="",quoted=false,closed=false
        for ch in line {
            if ch=="\"" {
                if quoted {quoted=false;closed=true}
                else if closed {value.append(ch);closed=false;quoted=true}
                else if value.isEmpty {quoted=true}
                else {return nil}
            } else if ch=="," && !quoted {
                fields.append(value);value="";closed=false
            } else {
                if closed {return nil}
                value.append(ch)
            }
        }
        guard !quoted else {return nil}
        fields.append(value)
        return fields
    }
    private static func eci(_ bytes:Data)->[Entry]? {
        guard let data=String(data:bytes,encoding:.utf8) else {return nil}
        let lines=data.split(whereSeparator:{$0.isNewline})
        guard lines.count>1,let header=csv(lines[0]),Set(header).count==header.count,
              let name=header.firstIndex(of:"Display name"),let org=header.firstIndex(of:"Organization"),
              let score=header.firstIndex(of:"eci"),let low=header.firstIndex(of:"eci_ci_low"),
              let high=header.firstIndex(of:"eci_ci_high"),let date=header.firstIndex(of:"date"),
              let group=header.firstIndex(of:"Accessibility group"),let access=header.firstIndex(of:"Model accessibility")
        else {return nil}
        var rows=[Entry]()
        for line in lines.dropFirst() {
            guard let row=csv(line),row.count==header.count,valid(row[name]),row[org].isEmpty || valid(row[org]),
                  valid(row[group]),valid(row[access]),let value=Double(row[score]),(-500...1000).contains(value),
                  row[date].count==10,(try? Date.ISO8601FormatStyle().parse(row[date]+"T00:00:00Z")) != nil
            else {return nil}
            let a=Double(row[low]),b=Double(row[high])
            if let a,let b {
                guard a>=(-1000),a<=value,value<=b,b<=2000 else {return nil}
            } else if !row[low].isEmpty || !row[high].isEmpty {return nil}
            rows.append(Entry(name:row[name],organization:row[org],license:row[access],
                              rank:0,score:value,low:a,high:b,samples:nil,release:row[date],accessGroup:row[group]))
        }
        rows.sort{$0.score>$1.score}
        var rank=0
        for i in rows.indices {
            if i==0 || rows[i-1].score != rows[i].score {rank=i+1}
            rows[i].rank=rank
        }
        return rows
    }
}

// A single request per board, no credentials, redirects or permanent
// session. Enforce the size limit also when the server omits Content-Length.
private final class RankingDownload:NSObject,URLSessionDataDelegate,@unchecked Sendable {
    let query:RankingQuery
    let done:(RankingSnapshot?,Data?,Bool)->Void
    private var transient=false
    var buffer=Data()
    init(_ query:RankingQuery,done:@escaping (RankingSnapshot?,Data?,Bool)->Void) {
        self.query=query;self.done=done
    }
    func start()->URLSessionDataTask {
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        config.httpShouldSetCookies=false;config.timeoutIntervalForResource=18
        let session=URLSession(configuration:config,delegate:self,delegateQueue:nil)
        var request=URLRequest(url:query.url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
        request.setValue(query.contentType,forHTTPHeaderField:"Accept")
        let task=session.dataTask(with:request)
        task.resume()
        session.finishTasksAndInvalidate()
        return task
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) {completionHandler(nil)}
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,
                    completionHandler:@escaping(URLSession.ResponseDisposition)->Void) {
        let code=(response as? HTTPURLResponse)?.statusCode ?? 0
        transient=[502,503,504].contains(code)
        let ok=code==200 && response.mimeType==query.contentType &&
            response.expectedContentLength<=RankingSnapshot.maxBytes
        completionHandler(ok ? .allow:.cancel)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data) {
        if data.count>RankingSnapshot.maxBytes-buffer.count {dataTask.cancel();return}
        buffer.append(data)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
        guard error==nil,let result=RankingSnapshot(buffer,query:query,checked:Date()) else {
            let code=(error as? URLError)?.code
            done(nil,nil,transient || code == .timedOut || code == .networkConnectionLost)
            return
        }
        done(result,buffer,false)
    }
}

final class RankingStore {
    private static let io=DispatchQueue(label:"local.orbit.rankings",qos:.utility)
    static let refreshPeriod:TimeInterval=3600
    private let folder:URL?
    private(set) var revision=0
    private var timer:Timer?
    private var task:URLSessionDataTask?
    private var changed:(()->Void)?
    private var attempts=[RankingQuery:Date]()
    private(set) var field=RankingField.overall,scope=RankingScope.all
    private(set) var snapshot:RankingSnapshot?
    private(set) var rows=[RankingSnapshot.Entry]()
    private(set) var failed=false
    private(set) var active=false
    private(set) var loading=false
    var offset=0,highlight:Int?
    private var preferences=Set<RankingField>()
    var query:RankingQuery {RankingQuery(field:field,filtered:scope != .all,preference:preferences.contains(field))}
    init(folder:URL?=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("local.clearlove.AgentIsland/arena-v1")) {
        self.folder=folder
    }
    private static func filtered(_ snapshot:RankingSnapshot?,query:RankingQuery,scope:RankingScope)->[RankingSnapshot.Entry] {
        if query.epoch {
            let entries=snapshot?.entries ?? []
            switch scope {
            case .all:return Array(entries.prefix(100))
            case .weights:return Array(entries.lazy.filter{$0.accessGroup=="Open weights"}.prefix(100))
            case .permissive:return []
            }
        }
        return snapshot?.entries.filter{scope.accepts($0.license)} ?? []
    }
    // Overview reads only the selected board's validated disk cache. In
    // particular it must never activate the Rankings tab's network scheduler.
    func offlineRows(_ deliver:@escaping ([RankingSnapshot.Entry],Date?)->Void) {
        let key=query,scope=self.scope
        guard let url=folder?.appendingPathComponent(key.cacheKey) else {deliver([],nil);return}
        Self.io.async {
            let saved=Self.cached(url,query:key)
            let rows=Self.filtered(saved,query:key,scope:scope)
            DispatchQueue.main.async {deliver(rows,saved?.checked)}
        }
    }
    private func filter() {
        rows=Self.filtered(snapshot,query:query,scope:scope)
        offset=0;highlight=nil
    }
    func position(_ index:Int)->Int {
        if scope == .all {return rows[index].rank}
        var first=index
        if query.epoch {
            while first>0 && rows[first-1].score==rows[index].score {first-=1}
        }
        return first+1
    }
    func select(_ field:RankingField,_ scope:RankingScope,preference:Bool?=nil) {
        let previous=query
        if field.multiple,let preference {
            if preference {preferences.insert(field)} else {preferences.remove(field)}
        }
        guard self.field != field || self.scope != scope || previous != query else {return}
        self.field=field;self.scope=scope
        if previous != query {
            let update=changed
            pause()
            if let update {show(update);update()}
        } else {filter();changed?()}
    }
    func show(_ changed:@escaping ()->Void) {
        guard !active else {return}
        active=true;self.changed=changed
        let key=query,serial=revision
        #if VERIFY
        if let source=ProcessInfo.processInfo.environment["ORBIT_RANK_FIXTURE"] {
            let file=URL(fileURLWithPath:source)
            let other=key.epoch || (key.agent && key.field == .coding) ? key.cacheKey:
                (key.category=="overall" ? key.config:key.category)+".json"
            let path=key.field == .overall && !key.epoch ? file:file.deletingLastPathComponent().appendingPathComponent(other)
            if let data=try? Data(contentsOf:path) {
                snapshot=RankingSnapshot(data,query:key,checked:Date())
                filter()
            }
        }
        failed=snapshot==nil
        #else
        loading=true
        let url=folder?.appendingPathComponent(key.cacheKey)
        Self.io.async { [weak self] in
            let saved=url.flatMap{Self.cached($0,query:key)}
            DispatchQueue.main.async {
                guard let self,serial==self.revision else {return}
                self.snapshot=saved
                self.filter()
                self.loading=false
                let delay=(saved?.checked.timeIntervalSinceNow ?? -.infinity)+Self.refreshPeriod
                if delay>0 {self.schedule(delay)}
                else {self.refresh()}
                self.changed?()
            }
        }
        #endif
    }
    static func cached(_ file:URL,query:RankingQuery)->RankingSnapshot? {
        guard let info=try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.contentModificationDateKey,.fileSizeKey]),
              info.isRegularFile==true,info.isSymbolicLink==false,let size=info.fileSize,size<=RankingSnapshot.maxBytes,
              let date=info.contentModificationDate,date.timeIntervalSinceNow<60,let data=try? Data(contentsOf:file)
        else {return nil}
        return RankingSnapshot(data,query:query,checked:date)
    }
    func pause() {
        guard active else {return}
        revision+=1
        timer?.invalidate();timer=nil;task?.cancel();task=nil
        changed=nil;active=false;loading=false;failed=false
        snapshot=nil;filter()
    }
    private func schedule(_ delay:TimeInterval) {
        timer?.invalidate()
        timer=Timer.scheduledTimer(withTimeInterval:max(delay,1),repeats:false){[weak self] _ in self?.refresh()}
        timer?.tolerance=min(30,delay/10)
    }
    func refresh() {
        #if !VERIFY
        guard active,!loading else {return}
        let key=query,serial=revision
        let remaining=(attempts[key]?.timeIntervalSinceNow ?? -.infinity)+15
        if remaining>0 {
            if snapshot==nil {scheduleRetry(remaining)}
            else if let snapshot, -snapshot.checked.timeIntervalSinceNow>=Self.refreshPeriod {
                failed=true
                schedule(remaining)
            }
            return
        }
        load(key,serial:serial,retry:true)
        #endif
    }
    #if !VERIFY
    private func load(_ key:RankingQuery,serial:Int,retry:Bool) {
        timer?.invalidate();timer=nil
        loading=true;attempts[key]=Date();changed?()
        task=RankingDownload(key){ [weak self] result,data,transient in
            DispatchQueue.main.async {
                guard let self,self.revision==serial else {return}
                self.task=nil;self.loading=false
                if let result,let data,(result.published ?? "") >= (self.snapshot?.published ?? "") {
                    if let folder=self.folder {
                        Self.io.async {
                            try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                            try? data.write(to:folder.appendingPathComponent(key.cacheKey),options:.atomic)
                        }
                    }
                    let old=self.offset
                    self.snapshot=result;self.filter()
                    self.offset=min(old,max(0,self.rows.count-1))
                    self.failed=false
                    self.schedule(Self.refreshPeriod)
                } else if retry && transient {
                    self.loading=true
                    self.timer=Timer.scheduledTimer(withTimeInterval:2,repeats:false){[weak self] _ in
                        guard let self,self.revision==serial else {return}
                        self.load(key,serial:serial,retry:false)
                    }
                } else {
                    self.failed=true
                    self.schedule(600)
                }
                self.changed?()
            }
        }.start()
    }
    private func scheduleRetry(_ delay:TimeInterval) {
        timer?.invalidate()
        loading=true
        changed?()
        timer=Timer.scheduledTimer(withTimeInterval:max(1,delay),repeats:false){[weak self] _ in
            self?.loading=false
            self?.refresh()
        }
    }
    #endif
    deinit {timer?.invalidate();task?.cancel()}
}
