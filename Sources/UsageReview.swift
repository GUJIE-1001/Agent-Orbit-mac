import Foundation
import Darwin

extension Calendar {
    // Adjacent records often share a calendar bucket. Use half-open bounds
    // so a reset at midnight or a repeated DST hour starts a new bucket.
    func reviewStart(_ unit:Component,for date:Date,reusing interval:inout DateInterval?)->Date? {
        if let interval,date>=interval.start,date<interval.end {return interval.start}
        interval=dateInterval(of:unit,for:date)
        return interval?.start
    }
}

// Transient evidence only. No raw messages or path-bearing records are persisted.
struct UsageFact {
    let service:ServiceCard
    let date:Date
    let tokens:Int
    var path:String? = nil
    var cache:CacheSample? = nil
    var interval:DateInterval? = nil
    var model:String? = nil
    var input:Int? = nil
    var output:Int? = nil
    var cacheWrite:Int? = nil
    var projectRoot:String? = nil
    var api:APITally? = nil

    static func localPath(_ raw:String?) -> String? {
        guard var path=raw,!path.isEmpty,path.utf8.count<=4096 else {return nil}
        if path.hasPrefix("file:") {
            guard path.rangeOfCharacter(from:.controlCharacters)==nil,
                  let url=URL(string:path),url.isFileURL,url.user==nil,url.password==nil,
                  url.port==nil,url.query==nil,url.fragment==nil,
                  ["","localhost"].contains(url.host?.lowercased() ?? "") else {return nil}
            path=url.path
        }
        guard path.hasPrefix("/"),!path.hasPrefix("//"),path.rangeOfCharacter(from:.controlCharacters)==nil else {return nil}
        // Lexical normalization only. Never walk the filesystem, mount shares or
        // infer a repo name from a client cache folder.
        var parts=[Substring]()
        for part in path.split(separator:"/") where part != "." {
            if part==".." {
                guard !parts.isEmpty else {return nil}
                parts.removeLast()
            } else {parts.append(part)}
        }
        return "/"+parts.joined(separator:"/")
    }
}

// Shared by on-demand readers only. Look at named metadata fields, never
// message content, tool arguments, encoded folder names, git files or titles.
struct ProjectLocation {
    var path:String?,root:String?
    private static let cwdKeys=["cwd","working_directory","workingDirectory","currentWorkingDirectory","directory"]
    private static let rootKeys=["repoRoot","repo_root","repositoryRoot","repository_root","gitRoot","git_root",
        "repoPath","repo_path","repositoryPath","repository_path","projectDir","project_dir","workspaceFolder",
        "projectRoot","project_root","workspaceRoot","workspace_root","workspacePath","workspace_path",
        "workspaceUri","workspace_uri","projectPath","project_path","workspace"]
    private static let folderKeys=["workspaceFolders","workspace_folders","workspaceRoots","workspace_roots","workspaces"]
    static let tags=["usage","cwd","workspace","project","repo","working","currentWorkingDirectory",
                     "directory","metadata","path","git"].map{Data(("\""+$0).utf8)}

    private static func field(_ value:Any?)->String? {
        let object=value as? JSON
        let uri=(object?["uri"] as? JSON) ?? object
        if let scheme=uri?["scheme"] as? String,scheme.lowercased() != "file" {return ""}
        if let host=uri?["authority"] as? String,!["","localhost"].contains(host.lowercased()) {return ""}
        let path=object?["uri"] as? String ?? uri?["fsPath"] ?? uri?["path"] ?? uri?["root"] ?? value
        guard let raw=path as? String else {return nil}
        // Explicit invalid paths supersede older session state.
        return raw.utf8.count<=4096 ? raw:""
    }

    mutating func update(_ row:JSON) {
        if let metadata=row["metadata"] as? JSON {apply(metadata)}
        apply(row)
    }
    private mutating func apply(_ row:JSON) {
        let location=row["path"] as? JSON,git=row["git"] as? JSON
        let cwd=Self.field(location?["cwd"]) ?? Self.cwdKeys.lazy.compactMap{Self.field(row[$0])}.first
        var declared=Self.field(location?["root"]) ?? Self.field(git?["root"]) ?? Self.field(git?["worktree"])
        if declared==nil {
            declared=Self.field(row["repository"] as? JSON) ?? Self.field(row["repo"] as? JSON) ?? Self.field(row["project"] as? JSON)
        }
        if declared==nil {declared=Self.rootKeys.lazy.compactMap{Self.field(row[$0])}.first}
        if declared==nil,let folders=Self.folderKeys.lazy.compactMap({row[$0] as? [Any]}).first {
            declared=folders.count==1 ? Self.field(folders.first):""
        }
        if let current=cwd ?? declared {
            if current != path {
                let keep=UsageFact.localPath(current).flatMap { path in
                    UsageFact.localPath(root ?? self.path).map{path==$0 || path.hasPrefix($0+"/")}
                } ?? false
                if !keep {root=nil}
            }
            path=current
        }
        if let declared {root=declared}
    }
}

// Only inspect directory metadata below the local home. Check the kernel's
// cached mount table before walking a component, and never follow a link
// implicitly. A missing, inaccessible or external target keeps its log path.
private struct LocalProjectAliases {
    let home=NSHomeDirectory()
    private var excluded=[String]()
    private var remaining=512
    init() {
        let count=getfsstat(nil,0,MNT_NOWAIT)
        guard home.hasPrefix("/Users/"),home.split(separator:"/").count==2,count>0,count<4096 else {
            remaining=0;return
        }
        var mounts=Array(repeating:statfs(),count:Int(count)+8)
        let bytes=Int32(mounts.count*MemoryLayout<statfs>.stride)
        let actual=getfsstat(&mounts,bytes,MNT_NOWAIT)
        guard actual>0,actual<mounts.count else {remaining=0;return}
        let base=home.lowercased()
        excluded=[base+"/library",base+"/.ssh",base+"/.gnupg"]
        for mount in mounts.prefix(Int(actual)) {
            var path=withUnsafeBytes(of:mount.f_mntonname){String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self)}.lowercased()
            if path.hasPrefix("/system/volumes/data/users/") {path.removeFirst("/system/volumes/data".count)}
            guard path != "/" else {continue}
            if base==path || base.hasPrefix(path+"/") {remaining=0;return}
            if path.hasPrefix(base+"/") {excluded.append(path)}
        }
    }
    mutating func canonical(_ path:String)->String {
        guard remaining>0,path.hasPrefix(home+"/") else {return path}
        remaining-=1
        let flags=O_DIRECTORY|O_EVTONLY|O_CLOEXEC|O_NOFOLLOW_ANY|O_NONBLOCK
        var current=path
        for _ in 0..<8 {
            let folded=current.lowercased()
            guard current.hasPrefix(home+"/"),!excluded.contains(where:{folded==$0 || folded.hasPrefix($0+"/")}),
                  current.utf8.count<Int(PATH_MAX) else {return path}
            let fd=open(current,flags)
            if fd>=0 {
                defer {close(fd)}
                var name=[CChar](repeating:0,count:Int(PATH_MAX))
                guard fcntl(fd,F_GETPATH,&name)==0,let actual=String(validatingUTF8:name),
                      actual.hasPrefix(home+"/") else {return path}
                return actual
            }
            guard errno==ELOOP else {return path}
            let parts=current.dropFirst(home.count).split(separator:"/")
            guard parts.count<=48 else {return path}
            var parent=home,found=false
            for (i,part) in parts.enumerated() {
                let directory=open(parent,flags)
                guard directory>=0 else {return path}
                var bytes=[UInt8](repeating:0,count:Int(PATH_MAX))
                let n=readlinkat(directory,String(part),&bytes,bytes.count)
                close(directory)
                if n>0 {
                    guard n<bytes.count,let link=String(bytes:bytes.prefix(n),encoding:.utf8) else {return path}
                    let destination=link.hasPrefix("/") ? link:parent+"/"+link
                    let suffix=parts.dropFirst(i+1).joined(separator:"/")
                    guard let next=UsageFact.localPath(destination+"/"+suffix) else {return path}
                    current=next;found=true;break
                }
                parent+="/"+part
            }
            if !found {return path}
        }
        return path
    }
}

extension UsageFact {
    // Called after reconciliation on the review queue, before applying a
    // service filter. Unrelated paths never merge by basename or common prefix.
    static func projects(_ input:[Self])->[Self] {
        var rawPaths=Set<String>()
        for row in input {
            guard let path=row.path else {continue}
            rawPaths.insert(path)
            if let root=row.projectRoot {rawPaths.insert(root)}
        }
        guard !rawPaths.isEmpty else {return input}
        var aliases=LocalProjectAliases(),paths=[String:String](),eligible=Set<String>(),roots=Set<String>()
        let generic:Set<String>=["users","home","shared","documents","desktop","downloads","library",
            "projects","work","workspace","workspaces","developer","development","code","repos",
            "repositories","github","git","src","tmp","volumes"]
        // A bounded metadata check must not depend on dictionary iteration
        // order. Paths beyond its budget still use exact lexical matching.
        for raw in rawPaths.sorted() {
            guard let literal=localPath(raw) else {continue}
            let path=aliases.canonical(literal)
            let parts=path.split(separator:"/")
            guard parts.count>1,parts.count>2 || !["users","home","volumes"].contains(parts[0].lowercased()) else {continue}
            paths[raw]=path
            if let name=parts.last,!generic.contains(name.lowercased()) {eligible.insert(path)}
        }
        var result=input
        for i in result.indices {
            // Most normalized log paths need no change. Preserve the shared
            // array until a row actually needs rewriting.
            if let raw=result[i].path,paths[raw] != raw {result[i].path=paths[raw]}
            guard let declared=result[i].projectRoot else {continue}
            result[i].projectRoot=nil
            if let path=result[i].path,let root=paths[declared],eligible.contains(root),path==root || path.hasPrefix(root+"/") {roots.insert(root)}
        }
        guard !roots.isEmpty else {return result}
        var assigned=[String:String]()
        for i in result.indices {
            guard let path=result[i].path else {continue}
            if let known=assigned[path] {result[i].path=known;continue}
            var candidate=path
            while !roots.contains(candidate),let slash=candidate.lastIndex(of:"/") {
                candidate.removeSubrange(slash...)
            }
            let project=candidate.isEmpty ? path:candidate
            assigned[path]=project
            result[i].path=project
        }
        return result
    }
}

struct ProjectRow {
    let path:String?
    let service:ServiceCard?
    let tokens:Int
    let cache:CacheSample
    let active:TimeInterval?
    let agents:[ServiceCard]

    private static func union(_ intervals:[DateInterval])->TimeInterval? {
        var stop=Date.distantPast,seconds=0.0
        for span in intervals.sorted(by:{$0.start<$1.start}) where span.end>stop {
            seconds+=span.end.timeIntervalSince(max(span.start,stop))
            stop=span.end
        }
        return seconds>0 ? seconds:nil
    }
    // Keep only indices in each group. A usage row also holds model, source
    // and billing evidence that neither grouping nor drill-down needs to copy.
    private init(_ facts:[UsageFact],_ indices:[Int],service:ServiceCard?=nil) {
        self.service=service
        path=facts[indices[0]].path
        var amount=0,sample=CacheSample(),spans=[DateInterval](),cards=Set<ServiceCard>()
        for i in indices {
            amount+=facts[i].tokens
            if let value=facts[i].cache {sample=sample+value}
            if let span=facts[i].interval {spans.append(span)}
            cards.insert(facts[i].service)
        }
        tokens=amount;cache=sample
        active=Self.union(spans)
        agents=cards.sorted{$0.key<$1.key}
    }
    static func group(_ facts:[UsageFact],selected:ServiceCard?=nil)->[Self] {
        let rows=facts.indices.lazy.filter{selected==nil || facts[$0].service==selected}
        return Dictionary(grouping:rows,by:{facts[$0].path}).values.map{Self(facts,$0)}.sorted {
            $0.tokens==$1.tokens ? ($0.path ?? "")<($1.path ?? ""):$0.tokens>$1.tokens
        }
    }
    static func details(_ facts:[UsageFact],path:String?,selected:ServiceCard?=nil)->[Self] {
        let rows=facts.indices.lazy.filter{facts[$0].path==path && (selected==nil || facts[$0].service==selected)}
        return Dictionary(grouping:rows,by:{facts[$0].service}).map{Self(facts,$1,service:$0)}.sorted {
            $0.tokens==$1.tokens ? ($0.service?.key ?? "")<($1.service?.key ?? ""):$0.tokens>$1.tokens
        }
    }
}

struct ReviewLedger {
    let range:DateInterval
    let calendar:Calendar
    private struct Key:Hashable {let card:ServiceCard,hour:Int}
    private var buckets=[Key:ProviderBucket]()

    static func period(_ span:TokenSpan,now:Date=Date(),calendar c:Calendar = .current)->DateInterval {
        let today=c.startOfDay(for:now),end=c.date(byAdding:.day,value:1,to:today)!
        let start:Date
        switch span {
        case .today:start=today
        case .week:start=c.date(byAdding:.day,value:-6,to:today)!
        case .month:start=c.date(byAdding:.month,value:-1,to:end)!
        case .year:start=c.date(byAdding:.year,value:-1,to:end)!
        case .all:start = .distantPast
        }
        return DateInterval(start:start,end:end)
    }
    init(book:TokenBook,providers:ProviderHistory,available:Set<Agent>,deepAPI:Bool,
         range:DateInterval,calendar:Calendar = .current) {
        self.range=range
        self.calendar=calendar
        // Same local buckets as TokenBook.series, explicitly excluding account
        // history. A profile provides no evidence of where a call was made.
        // A rolling window can start midway through an hour. Use the whole
        // bucket as an upper bound but keep only facts inside the window.
        let first=calendar.dateInterval(of:.hour,for:range.start)?.start ?? range.start
        func within(_ hour:Int)->Bool {
            Double(hour)>=first.timeIntervalSince1970 && Double(hour)<range.end.timeIntervalSince1970
        }
        for agent in available {
            let card=ServiceCard.native(agent)
            for (hour,n) in book.hours[agent] ?? [:] where within(hour) {
                buckets[Key(card:card,hour:hour)]=ProviderBucket(tokens:n,cache:book.caches[agent]?[hour] ?? CacheSample(),
                    api:book.apiHours[agent]?[hour] ?? APITally())
            }
            if agent == .claude || agent == .gemini {
                for (hour,n) in (agent == .claude ? book.claudeChat:book.chat).hours where within(hour) {
                    buckets[Key(card:card,hour:hour),default:ProviderBucket()].tokens+=n
                }
            }
            if agent == .claude && !deepAPI {
                for (hour,b) in book.deepHours where within(hour) {
                    let k=Key(card:card,hour:hour)
                    buckets[k]=(buckets[k] ?? ProviderBucket())+b
                }
            }
        }
        for (id,rows) in providers {
            for (hour,b) in rows where within(hour) {buckets[Key(card:.provider(id),hour:hour)]=b}
        }
    }
    // The mini panels reuse the indexed buckets, with no request log scan.
    func apiValues()->[ServiceCard:ModelPricing.Value] {
        var result=[ServiceCard:ModelPricing.Value]()
        for (key,b) in buckets {result[key.card,default:ModelPricing.Value()].merge(key.card,b.tokens,b.api)}
        return result
    }
    func reconcile(_ raw:[UsageFact])->[UsageFact] {
        var evidence=[Key:[Int]](),hour:DateInterval?
        for i in raw.indices {
            let row=raw[i]
            guard row.tokens>0,row.tokens<=1_000_000_000_000,row.date>=range.start,row.date<range.end else {continue}
            guard let start=calendar.reviewStart(.hour,for:row.date,reusing:&hour) else {continue}
            let k=Key(card:row.service,hour:Int(start.timeIntervalSince1970))
            if buckets[k]?.dailyTokens==0 {evidence[k,default:[]].append(i)}
        }
        var result=[UsageFact](),paths=[String:String]()
        result.reserveCapacity(evidence.values.reduce(buckets.count){$0+$1.count})
        for (k,b) in buckets {
            let rows=evidence[k] ?? []
            let sum=rows.reduce(0){$0+raw[$1].tokens}
            let cache=rows.reduce(CacheSample()){$0+(raw[$1].cache ?? CacheSample())}
            // If a file changed under us or a larger statement replaced an
            // hour, never take an arbitrary prefix or prorate it across paths.
            let matches=sum<=b.tokens
            let cacheMatches=matches && cache.hit<=b.cache.hit && cache.miss<=b.cache.miss
            let count=matches ? b.tokens-sum:b.tokens
            if matches {
                // Older ledgers may have no cache split. Keep verified paths
                // and times but suppress inconsistent cache percentages.
                for i in rows {
                    var row=raw[i]
                    if !cacheMatches {row.cache=nil}
                    if let path=row.path {
                        if let known=paths[path] {row.path=known}
                        else {
                            row.path=UsageFact.localPath(path)
                            if paths.count<512 {paths[path]=row.path}
                        }
                    }
                    row.interval=row.interval?.intersection(with:range)
                    result.append(row)
                }
            }
            let remaining=cacheMatches ? CacheSample(hit:b.cache.hit-cache.hit,miss:b.cache.miss-cache.miss):b.cache
            let at=Date(timeIntervalSince1970:Double(k.hour))
            if at>=range.start,count>0 || b.tokens==0 {
                // Statement-only and incremental logs may still carry model
                // evidence. Retain the balance only if it fits the ledger.
                var api=b.api
                if matches && api.priced>0 {
                    var used=APITally()
                    for i in rows {used.add(model:raw[i].model,tokens:raw[i].tokens)}
                    api.priced-=used.priced
                    api.dollars-=used.dollars
                }
                let valid=api.priced>0 && api.priced<=count && api.dollars>=0 &&
                    api.dollars<=Double(api.priced)*APIRates.maximum/1e6+1e-8
                result.append(UsageFact(service:k.card,date:at,tokens:count,cache:remaining.rate==nil ? nil:remaining,
                                        api:valid ? api:nil))
            }
        }
        return result
    }
}
