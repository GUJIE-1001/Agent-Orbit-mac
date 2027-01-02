import Foundation

func recapGitTests(_ check:(Bool,String)->Void) {
    let files=FileManager.default
    let home=URL(fileURLWithPath:files.currentDirectoryPath)
        .appendingPathComponent("build/recap-git-fixture-"+UUID().uuidString)
    let mine="fixture@example.invalid",other="another-fixture@example.invalid"
    let epoch=1_750_000_000
    let range=DateInterval(start:Date(timeIntervalSince1970:Double(epoch)),duration:600)
    func scan(_ urls:[URL],_ cancelled:()->Bool={false})->RecapGit {
        RecapGit.scan(paths:urls.map(\.path),range:range,home:home.path,cancelled:cancelled)
    }
    @discardableResult
    func git(_ repo:URL,_ args:[String],email:String?=nil,offset:Int=0)throws->Data {
        let process=Process(),pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:"/usr/bin/git")
        process.currentDirectoryURL=repo
        process.arguments=["--no-pager","-c","core.hooksPath=/dev/null","-c","core.fsmonitor=false"]+args
        let stamp="\(epoch+offset) +0000"
        process.environment=["HOME":home.path,"PATH":"/usr/bin:/bin","GIT_CONFIG_NOSYSTEM":"1",
            "GIT_CONFIG_GLOBAL":"/dev/null","GIT_CEILING_DIRECTORIES":home.path,"GIT_ALLOW_PROTOCOL":"",
            "GIT_AUTHOR_NAME":"Example","GIT_COMMITTER_NAME":"Example","GIT_AUTHOR_EMAIL":email ?? mine,
            "GIT_COMMITTER_EMAIL":mine,"GIT_AUTHOR_DATE":stamp,"GIT_COMMITTER_DATE":stamp]
        process.standardInput=FileHandle.nullDevice;process.standardOutput=pipe;process.standardError=FileHandle.nullDevice
        try process.run()
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus==0 else {throw CocoaError(.fileReadUnknown)}
        return data
    }
    func make(_ name:String,_ email:String?=nil)throws->URL {
        let repo=home.appendingPathComponent(name)
        try files.createDirectory(at:repo,withIntermediateDirectories:true)
        try git(repo,["init","--quiet","--template=","--initial-branch=main"])
        if let email {try git(repo,["config","user.email",email])}
        return repo
    }
    func commit(_ repo:URL,_ offset:Int,_ author:String)throws {
        try git(repo,["commit","--quiet","--no-gpg-sign","--allow-empty","-m","fixture"],email:author,offset:offset)
    }
    func remote(_ repo:URL,_ name:String,_ address:String,_ tip:String="HEAD")throws {
        try git(repo,["config","remote."+name+".url",address])
        try git(repo,["update-ref","refs/remotes/"+name+"/main",tip])
    }
    defer {try? files.removeItem(at:home)}
    do {
        let a=try make("example one",mine)
        try commit(a,0,mine)
        try commit(a,1,other)
        try remote(a,"origin","git@github.com:Owner/One.git")
        try remote(a,"backup","https://github.com/owner/one")
        try git(a,["update-ref","refs/remotes/origin/secondary","HEAD~1"])
        try commit(a,2,mine)
        try git(a,["symbolic-ref","refs/remotes/origin/alias","refs/heads/main"])
        try remote(a,"other","https://github.com.invalid/owner/one.git")
        let nested=a.appendingPathComponent("subfolder")
        try files.createDirectory(at:nested,withIntermediateDirectories:true)
        let before=try Data(contentsOf:a.appendingPathComponent(".git/index"))
        let first=scan([a,nested,a])
        let after=try Data(contentsOf:a.appendingPathComponent(".git/index"))
        check(first==RecapGit(commits:1,repos:1,created:1) && before==after,
              "Git recap deduplicates working directories, URL aliases and branch tips, excluding local-only commits and other authors")
        let b=try make("two")
        try commit(b,-1,other)
        try commit(b,599,mine)
        try commit(b,600,mine)
        try remote(b,"origin","ssh://git@github.com/owner/two.git")
        let unknown=scan([b])
        check(unknown.commits==nil && unknown.created==nil,"Git recap never guesses an identity from commit authors")
        try Data("[user]\n\temail = \(mine)\n".utf8).write(to:home.appendingPathComponent(".gitconfig"))
        let combined=scan([a,b])
        check(combined==RecapGit(commits:2,repos:2,created:1),
              "Git recap uses explicit local or fallback email, an exclusive end, and the original repository root")
        try git(b,["config","user.email","unused@example.invalid"])
        check(scan([b])==RecapGit(commits:0,repos:0,created:0),"repository email overrides global identity and observed zeros remain zeros")
        let shallow=try git(a,["rev-parse","HEAD~2"])
        try shallow.write(to:a.appendingPathComponent(".git/shallow"))
        let incomplete=scan([a])
        check(incomplete.partial && incomplete.commits==1 && incomplete.created==nil,"shallow roots are not repository creation evidence")
        let c=try make("local",mine)
        try commit(c,33,mine)
        try remote(c,"lookalike","https://github.com@other.invalid/owner/repo")
        let local=scan([c])
        check(local.created==1 && local.commits==nil && local.repos==nil && local.partial,"local roots count without treating lookalike domains as GitHub")
        try git(b,["config","includeIf.gitdir:/**.path",home.appendingPathComponent(".gitconfig").path])
        let conditional=scan([b])
        check(conditional.partial && conditional.commits==nil,"Git recap rejects conditional includes before inspecting refs")
        try git(c,["config","include.path",home.appendingPathComponent(".gitconfig").path])
        let blocked=scan([c])
        check(blocked.partial && blocked.created==nil,"Git recap rejects repository config includes before revision walks")
        let alias=home.appendingPathComponent("alias")
        try files.createSymbolicLink(at:alias,withDestinationURL:b)
        let invalid=scan([alias,home.appendingPathComponent("../other")])
        check(invalid.partial && invalid.commits==nil && invalid.created==nil,"Git recap skips symlinks and paths outside its trusted home")
        var calls=0
        check(scan([a,b]){calls+=1;return calls>3}==RecapGit(),"Git recap drops cancelled scans without publishing partial results")
    } catch {check(false,"Git recap isolated repository fixture setup")}
}
