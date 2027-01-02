import Foundation
import Darwin

// Only counts cross the recap boundary. A local tracking ref is evidence of
// reachable history, not a live check of a server or a count of push events.
struct RecapGit:Equatable {
    var commits:Int?
    var repos:Int?
    var created:Int?
    var partial=false

    static let queue=DispatchQueue(label:"local.orbit.recap.git",qos:.utility)
    static func scan(paths:[String],range:DateInterval,cancelled:()->Bool)->Self {
        #if VERIFY
        // Never consult the real user's Git identity or refs from UI fixtures.
        return Self()
        #else
        return scan(paths:paths,range:range,home:NSHomeDirectory(),cancelled:cancelled)
        #endif
    }

    // The test suite supplies its own isolated home, including .gitconfig.
    static func scan(paths:[String],range:DateInterval,home:String,cancelled:()->Bool)->Self {
        guard !paths.isEmpty,!cancelled(),range.duration>0 else {return Self()}
        guard let reader=GitReader(home:home) else {return Self(partial:true)}
        var result=Self(),seen=Set<String>(),ids=Set<String>(),repos=Set<String>(),roots=Set<String>()
        var global:Data?,checkedGlobal=false
        let start=range.start.timeIntervalSince1970,end=range.end.timeIntervalSince1970
        func included(_ time:Double)->Bool {time>=start && time<end}
        for path in paths.prefix(128) {
            if cancelled() {return Self()}
            if reader.expired || seen.count>=32 {result.partial=true;break}
            guard let dir=reader.repository(path) else {result.partial=true;continue}
            guard seen.insert(dir).inserted else {continue}
            guard let config=reader.config(dir,cancelled) else {result.partial=true;continue}
            if config.email==nil && !checkedGlobal {
                checkedGlobal=true
                global=reader.globalEmail(cancelled)
            }
            guard let email=config.email ?? global else {result.partial=true;continue}
            // A shallow boundary can masquerade as a new root. Walk all
            // local refs so a recent orphan branch cannot reset the date.
            if !reader.exists(dir+"/shallow"),
               let history=reader.history(dir,["--max-parents=0","--branches","--tags","--remotes","HEAD"],email,cancelled),
               let first=history.min(by:{$0.time<$1.time}) {
                if first.mine && included(first.time) {roots.insert(first.id)}
                result.created=roots.count
            } else {result.partial=true}
            guard !config.remotes.isEmpty else {continue}
            guard let branches=reader.tracking(dir,cancelled) else {result.partial=true;continue}
            for (remote,repo) in config.remotes {
                if cancelled() {return Self()}
                guard let tips=branches[remote],!tips.isEmpty,tips.count<=512,
                      let history=reader.history(dir,Array(tips),email,cancelled),!history.isEmpty else {
                    result.partial=true;continue
                }
                for entry in history where entry.mine && included(entry.time) {
                    ids.insert(entry.id)
                    repos.insert(repo)
                }
                result.commits=ids.count
                result.repos=repos.count
            }
        }
        if paths.count>128 || (result.created != nil && result.commits==nil) {result.partial=true}
        return cancelled() ? Self():result
    }
}

private struct GitReader {
    let home:String,git:String
    private let mounts:Set<String>
    private let end=ProcessInfo.processInfo.systemUptime+6
    var expired:Bool {ProcessInfo.processInfo.systemUptime>=end}
    private let owner=geteuid()

    init?(home:String) {
        let base=NSHomeDirectory()
        guard base.hasPrefix("/Users/"),home==base || home.hasPrefix(base+"/"),
              home==URL(fileURLWithPath:home).standardizedFileURL.path,
              let executable=["/Library/Developer/CommandLineTools/usr/bin/git",
                              "/Applications/Xcode.app/Contents/Developer/usr/bin/git"].first(where:{
                  var info=stat()
                  return lstat($0,&info)==0 && info.st_uid==0 && info.st_mode&S_IFMT==S_IFREG && info.st_mode&0o022==0
              }) else {return nil}
        self.home=home;git=executable
        // Consult the cached mount table before walking a path. Resolving a
        // symlink or probing a network volume can itself trigger network I/O.
        let count=getfsstat(nil,0,MNT_NOWAIT)
        guard count>0,count<4096 else {return nil}
        var table=Array(repeating:statfs(),count:Int(count)+8)
        let actual=getfsstat(&table,Int32(table.count*MemoryLayout<statfs>.stride),MNT_NOWAIT)
        guard actual>0,actual<table.count else {return nil}
        var blocked=Set<String>()
        for row in table.prefix(Int(actual)) {
            var path=withUnsafeBytes(of:row.f_mntonname){String(decoding:$0.prefix{$0 != 0},as:UTF8.self)}.lowercased()
            if path.hasPrefix("/system/volumes/data/users/") {path.removeFirst("/system/volumes/data".count)}
            guard path != "/" else {continue}
            if home.lowercased()==path || home.lowercased().hasPrefix(path+"/") {return nil}
            if path.hasPrefix(home.lowercased()+"/") {blocked.insert(path)}
        }
        mounts=blocked
    }

    func exists(_ path:String)->Bool {
        if mounts.contains(path.lowercased()) {return true}
        var info=stat()
        return lstat(path,&info)==0 || errno != ENOENT
    }
    private func trusted(_ path:String,folder:Bool=false)->Bool {
        var s=stat()
        return !mounts.contains(path.lowercased()) && lstat(path,&s)==0 && s.st_uid==owner &&
            s.st_mode&S_IFMT==(folder ? S_IFDIR:S_IFREG) && s.st_mode&0o022==0
    }
    func repository(_ input:String)->String? {
        guard input.utf8.count<=4096,input.hasPrefix(home+"/"),input.rangeOfCharacter(from:.controlCharacters)==nil else {return nil}
        let parts=input.dropFirst(home.count+1).split(separator:"/")
        guard let first=parts.first,parts.count<=48,!["library",".ssh",".gnupg",".aws"].contains(first.lowercased()) else {return nil}
        var path=home
        for part in parts {
            guard part != ".",part != "..",part.lowercased() != ".git" else {return nil}
            path+="/"+part
            guard trusted(path,folder:true) else {return nil}
        }
        while path != home {
            let dir=path+"/.git"
            if exists(dir) {
                guard !mounts.contains(where:{$0.hasPrefix(dir.lowercased()+"/")}),
                      trusted(dir,folder:true),trusted(dir+"/HEAD"),trusted(dir+"/config"),
                      trusted(dir+"/objects",folder:true),trusted(dir+"/refs",folder:true) else {return nil}
                for name in ["objects/info","objects/pack","refs/remotes","refs/heads","refs/tags","info"] {
                    if exists(dir+"/"+name) && !trusted(dir+"/"+name,folder:true) {return nil}
                }
                for name in ["packed-refs","shallow"] {
                    if exists(dir+"/"+name) && !trusted(dir+"/"+name) {return nil}
                }
                for name in ["commondir","config.worktree","objects/info/alternates","objects/info/http-alternates","info/grafts"] {
                    if exists(dir+"/"+name) {return nil}
                }
                return dir
            }
            path=String(path.prefix(upTo:path.lastIndex(of:"/")!))
        }
        return nil
    }

    // Invoke only built-in, read-only commands. No shell, inherited Git
    // environment, working-tree filters, signature display or lazy fetching.
    private func run(_ args:[String],dir:String?=nil,limit:Int,_ cancelled:()->Bool)->Data? {
        guard !cancelled(),!expired else {return nil}
        let process=Process(),pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:git)
        process.currentDirectoryURL=URL(fileURLWithPath:"/")
        process.qualityOfService = .utility
        process.environment=["HOME":"/dev/null","XDG_CONFIG_HOME":"/dev/null","PATH":"/dev/null","LC_ALL":"C",
            "GIT_EXEC_PATH":"/dev/null","GIT_CONFIG_GLOBAL":"/dev/null","GIT_CONFIG_NOSYSTEM":"1",
            "GIT_ATTR_NOSYSTEM":"1","GIT_OPTIONAL_LOCKS":"0","GIT_TERMINAL_PROMPT":"0",
            "GIT_ALLOW_PROTOCOL":"","GIT_NO_LAZY_FETCH":"1","GIT_NO_REPLACE_OBJECTS":"1"]
        var flags=["--no-pager","--no-lazy-fetch","-c","core.hooksPath=/dev/null","-c","core.fsmonitor=false",
                   "-c","protocol.allow=never","-c","credential.helper=","-c","log.showSignature=false",
                   "-c","maintenance.auto=false","-c","gc.auto=0"]
        if let dir {flags.append("--git-dir="+dir)}
        process.arguments=flags+args
        process.standardInput=FileHandle.nullDevice
        process.standardOutput=pipe
        process.standardError=FileHandle.nullDevice
        do {try process.run()} catch {return nil}
        defer {if process.isRunning {process.terminate()};try? pipe.fileHandleForReading.close()}
        let until=min(end,ProcessInfo.processInfo.systemUptime+1.5)
        var descriptor=pollfd(fd:pipe.fileHandleForReading.fileDescriptor,events:Int16(POLLIN),revents:0)
        var data=Data(),buffer=[UInt8](repeating:0,count:65536)
        while !cancelled(),ProcessInfo.processInfo.systemUptime<until {
            let ready=poll(&descriptor,1,20)
            if ready<0 {if errno==EINTR {continue};return nil}
            if ready==0 {continue}
            let n=read(descriptor.fd,&buffer,buffer.count)
            guard n>=0,data.count+n<=limit else {return nil}
            if n==0 {
                if process.isRunning {usleep(1000);continue}
                return process.terminationStatus==0 ? data:nil
            }
            data.append(contentsOf:buffer.prefix(n))
        }
        return nil
    }

    struct Config {
        var email:Data?
        var remotes=[String:String]()
    }
    private func address(_ value:String)->Data? {
        let parts=value.split(separator:"@",omittingEmptySubsequences:false)
        guard parts.count==2,parts.allSatisfy({!$0.isEmpty}),value.utf8.count<=320,
              value.rangeOfCharacter(from:.whitespacesAndNewlines.union(.controlCharacters))==nil else {return nil}
        return Data(value.utf8)
    }
    func globalEmail(_ cancelled:()->Bool)->Data? {
        let file=home+"/.gitconfig"
        guard trusted(file),let bytes=run(["config","--no-includes","--file",file,"--get","user.email"],limit:512,cancelled),
              bytes.last==10,let value=String(data:bytes.dropLast(),encoding:.utf8) else {return nil}
        return address(value)
    }
    func config(_ dir:String,_ cancelled:()->Bool)->Config? {
        // Read a restricted set of keys outside any repository, before
        // allowing Git to load this local config for its revision walk.
        let pattern=#"^(user\.email|remote\..*\.(url|promisor)|include(if\..*)?\.path|core\.(repositoryformatversion|worktree)|extensions\..*)$"#
        guard let data=run(["config","--no-includes","--file",dir+"/config","--null","--get-regexp",pattern],limit:65536,cancelled) else {return nil}
        var result=Config(),urls=Set<String>()
        for pair in data.split(separator:0) {
            guard let index=pair.firstIndex(of:10),let key=String(data:pair[..<index],encoding:.utf8),
                  let value=String(data:pair[(index+1)...],encoding:.utf8) else {return nil}
            if key=="user.email" {
                guard let email=address(value) else {return nil}
                result.email=email
            } else if key.hasPrefix("remote."),key.hasSuffix(".url") {
                let name=String(key.dropFirst(7).dropLast(4))
                guard !name.isEmpty,!name.contains("/"),urls.insert(name).inserted else {return nil}
                result.remotes[name]=Self.github(value)
            } else if key != "core.repositoryformatversion" && key != "extensions.objectformat" {return nil}
        }
        return result
    }
    private static func github(_ raw:String)->String? {
        var value=raw.lowercased()
        let prefixes=["https://github.com/","https://github.com:443/","git@github.com:","git://github.com/",
                      "ssh://github.com/","ssh://git@github.com/","ssh://git@github.com:22/"]
        guard let prefix=prefixes.first(where:{value.hasPrefix($0)}) else {return nil}
        value.removeFirst(prefix.count)
        if value.hasSuffix("/") {value.removeLast()}
        if value.hasSuffix(".git") {value.removeLast(4)}
        let pair=value.split(separator:"/",omittingEmptySubsequences:false)
        guard pair.count==2,(1...39).contains(pair[0].count),(1...100).contains(pair[1].count),
              pair[1] != ".",pair[1] != "..",pair[0].allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber || $0=="-")}),
              pair[1].allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0))}) else {return nil}
        return value
    }

    private func objectID(_ bytes:Data)->String? {
        guard bytes.count==40 || bytes.count==64,bytes.allSatisfy({(48...57).contains($0) || (97...102).contains($0)}) else {return nil}
        return String(decoding:bytes,as:UTF8.self)
    }
    func tracking(_ dir:String,_ cancelled:()->Bool)->[String:Set<String>]? {
        guard let data=run(["for-each-ref","--format=%(objectname)%09%(refname:strip=2)%09%(symref)","refs/remotes/"],
                           dir:dir,limit:512*1024,cancelled) else {return nil}
        var tips=[String:Set<String>]()
        for line in data.split(separator:10) {
            let columns=line.split(separator:9,omittingEmptySubsequences:false)
            guard columns.count==3,let id=objectID(columns[0]),let slash=columns[1].firstIndex(of:47) else {return nil}
            guard columns[2].isEmpty else {continue}
            let name=String(decoding:columns[1][..<slash],as:UTF8.self)
            if columns[1][(slash+1)...] != Data("HEAD".utf8) {tips[name,default:[]].insert(id)}
        }
        return tips
    }
    struct Entry {let id:String,time:Double,mine:Bool}
    func history(_ dir:String,_ tips:[String],_ email:Data,_ cancelled:()->Bool)->[Entry]? {
        let args=["rev-list","--no-commit-header","--format=%H%x09%at%x09%ae","--max-count=50001"]+tips+["--"]
        guard let data=run(args,dir:dir,limit:6*1024*1024,cancelled) else {return nil}
        var entries=[Entry]()
        for line in data.split(separator:10) {
            if entries.count>=50000 || (entries.count%512==0 && (cancelled() || expired)) {return nil}
            let row=line.split(separator:9,omittingEmptySubsequences:false)
            guard row.count==3,let id=objectID(row[0]),let stamp=Int(String(decoding:row[1],as:UTF8.self)),stamp>0 else {return nil}
            entries.append(Entry(id:id,time:Double(stamp),mine:row[2]==email))
        }
        return entries
    }
}
