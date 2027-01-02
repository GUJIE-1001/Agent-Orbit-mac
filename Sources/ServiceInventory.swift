import AppKit
import Darwin

// Presence is independent of permission to query a service. Discovery reads
// app metadata, executable status and session file attributes only. Call it
// on a utility queue, never during drawing or a scroll gesture.
struct ServiceInventory: Equatable {
    var native:Set<Agent> = []
    var providers:Set<ProviderID> = []
    var nativeActivity:[Agent:Date] = [:]
    var providerActivity:[ProviderID:Date] = [:]

    private mutating func add(_ client:ServiceCard, at date:Date? = nil) {
        switch client {
        case .native(let id):
            if date==nil {native.insert(id)}
            if let date {nativeActivity[id]=max(date,nativeActivity[id] ?? .distantPast)}
        case .provider(let id):
            if date==nil {providers.insert(id)}
            if let date {providerActivity[id]=max(date,providerActivity[id] ?? .distantPast)}
        }
    }

    private static let apps:[String:ServiceCard] = {
        var result:[String:ServiceCard]=[
            "Codex":.native(.openAI), "ChatGPT":.native(.openAI),
            "Gemini":.native(.gemini),
            "Antigravity":.native(.antigravity), "Antigravity IDE":.native(.antigravity), "Google Antigravity":.native(.antigravity),
            "Claude":.native(.claude), "Claude Code":.native(.claude)
        ]
        for id in ProviderID.allCases {
            for name in id.appNames {result[name] = .provider(id)}
        }
        return result
    }()
    private static let appsLower:[String:ServiceCard] = {
        Dictionary(apps.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
    }()

    private static let extraBundleIDs:[String:ServiceCard] = [
        "com.openai.chat":.native(.openAI),
        "com.google.antigravity":.native(.antigravity),
        "com.google.antigravity-ide":.native(.antigravity),
        "com.google.antigravity.ide":.native(.antigravity),
        "com.todesktop.230313mzl4w4u92":.provider(.cursor),
        "com.cursor.app":.provider(.cursor),
        "com.anysphere.cursor":.provider(.cursor),
        "ai.opencode.desktop":.provider(.opencode),
        "dev.opencode.app":.provider(.opencode),
        "ai.opencode.app":.provider(.opencode),
        "ai.openclaw.app":.provider(.openclaw),
        "ai.openclaw.desktop":.provider(.openclaw),
        "com.tencent.workbuddy":.provider(.workbuddy),
        "ai.workbuddy.app":.provider(.workbuddy),
        "com.tencent.workbuddy.ai":.provider(.workbuddy),
        "com.tencent.codebuddy":.provider(.tencent),
        "com.tencent.codebuddyide":.provider(.tencent),
        "com.tencent.codebuddy.cn":.provider(.tencent),
        "com.moonshot.kimi":.provider(.kimi),
        "com.moonshot.kimidesktop":.provider(.kimi),
        "ai.moonshot.kimi":.provider(.kimi),
        "com.bytedance.doubao":.provider(.doubao),
        "com.volcengine.doubao":.provider(.doubao),
        "com.alibaba.qwen":.provider(.qwen),
        "com.aliyun.tongyi":.provider(.qwen)
    ]

    static func match(_ identifier:String?,_ name:String?)->ServiceCard? {
        if let agent=Agent.find(identifier,name:name) {return .native(agent)}
        if let id=identifier?.lowercased(),let card=extraBundleIDs[id] {return card}
        return name.flatMap{apps[$0] ?? appsLower[$0.lowercased()]}
    }

    // General cloud management tools, browsers and the unrelated Unix dsh
    // command are insufficient evidence of an AI account.
    private static let tools:[String:ServiceCard] = [
        "codex":.native(.openAI), "claude":.native(.claude),
        "gemini":.native(.gemini), "agy":.native(.antigravity),
        "grok":.provider(.grok), "deepseek-harness":.provider(.deepseek),
        "kimi":.provider(.kimi), "kimi-code":.provider(.kimi),
        "qwen":.provider(.qwen), "qwen-code":.provider(.qwen),
        "mmx":.provider(.minimax), "minimax-code":.provider(.minimax),
        "zcode":.provider(.glm),"codebuddy":.provider(.tencent),"workbuddy":.provider(.workbuddy),
        "hermes":.provider(.hermes),"openclaw":.provider(.openclaw),
        "opencode":.provider(.opencode),"cursor":.provider(.cursor),"cursor-agent":.provider(.cursor),
        "copilot":.provider(.copilot)
    ]

    static func detect() -> ServiceInventory {
        let home=fm.homeDirectoryForCurrentUser
        let workspace=NSWorkspace.shared
        var known=Agent.allCases.compactMap {workspace.urlForApplication(withBundleIdentifier:$0.bundle)}
        for alt in ["com.google.Antigravity","com.google.antigravity-ide","com.openai.chat"] + Array(extraBundleIDs.keys) {
            if let url=workspace.urlForApplication(withBundleIdentifier:alt),!known.contains(url) {known.append(url)}
        }
        let running=workspace.runningApplications.compactMap { app -> (String?,String?)? in
            guard !app.isTerminated,app.activationPolicy == .regular else {return nil}
            return (app.bundleIdentifier,app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent)
        }
        var bins=["/opt/homebrew/bin","/usr/local/bin","/opt/local/bin"].map {URL(fileURLWithPath:$0)} +
            [".local/bin",".bun/bin",".npm-global/bin",".volta/bin",".grok/bin",
             ".claude/local",".kimi-code/bin",".zcode/cli/bin",".npm/bin",".local/share/pnpm",
             ".local/share/mise/shims",".asdf/shims"].map {home.appendingPathComponent($0)}
        if let gemApp=workspace.urlForApplication(withBundleIdentifier:Agent.gemini.bundle),
           fm.fileExists(atPath:home.appendingPathComponent(".gemini/antigravity").path) {
            bins.append(gemApp.appendingPathComponent("Contents/Helpers"))
        }
        for dir in [".nvm/versions/node",".local/share/fnm/node-versions","Library/Application Support/fnm/node-versions"] {
            let folder=home.appendingPathComponent(dir)
            if let children=try? fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles]) {
                for child in children.prefix(32) where child.lastPathComponent.hasPrefix("v") {
                    bins.append(child.appendingPathComponent(dir.hasPrefix(".nvm/") ? "bin":"installation/bin"))
                }
            }
        }
        var overrides=[String:String]()
        for key in ["GROK_HOME","KIMI_CODE_HOME","DSH_HOME","MINIMAX_DATA_DIR","MAVIS_DATA_DIR",
                    "HERMES_HOME","OPENCLAW_HOME","OPENCODE_DATA_DIR","XDG_DATA_HOME","COPILOT_HOME","CURSOR_HOME","GEMINI_HOME"] {
            if let raw=getenv(key) {overrides[key]=String(cString:raw)}
        }
        return detect(home:home, appRoots:[URL(fileURLWithPath:"/Applications"),home.appendingPathComponent("Applications")],
                      known:known, running:running, bins:bins, environment:overrides)
    }

    static func detect(home:URL, appRoots:[URL]=[], known:[URL]=[], running:[(String?,String?)]=[],
                       bins:[URL]=[], environment:[String:String]=[:], now:Date=Date()) -> ServiceInventory {
        var result=ServiceInventory()
        func app(_ id:String?,_ name:String?) {
            if let card=match(id,name) {result.add(card)}
        }
        for (id,name) in running {app(id,name)}
        func executable(_ url:URL) -> Bool {
            var info=stat()
            return stat(url.path,&info)==0 && info.st_mode & S_IFMT == S_IFREG &&
                info.st_size>0 && access(url.path,X_OK)==0
        }
        func inspect(_ url:URL) {
            guard !url.pathComponents.contains(where:{[".Trash",".Trashes"].contains($0)}),
                  let bundle=Bundle(url:url),let binary=bundle.executableURL,executable(binary)
            else {return}
            app(bundle.bundleIdentifier,url.deletingPathExtension().lastPathComponent)
        }
        for url in known {inspect(url)}
        for dir in appRoots {
            for name in apps.keys {
                let url=dir.appendingPathComponent(name+".app",isDirectory:true)
                if fm.fileExists(atPath:url.path) {inspect(url)}
            }
        }
        for (name,client) in tools where bins.contains(where:{executable($0.appendingPathComponent(name))}) {
            result.add(client)
        }
        if executable(home.appendingPathComponent(".dsh/bin/dsh")) ||
           bins.contains(where:{dir in
               let tool=dir.appendingPathComponent("dsh")
               return executable(tool) && tool.resolvingSymlinksInPath().path.lowercased().contains("deepseek")
           }) {result.add(.provider(.deepseek))}

        func base(_ path:String,_ key:String) -> URL {
            if let override=environment[key],override.hasPrefix("/"),override.count>1 {
                return URL(fileURLWithPath:override,isDirectory:true)
            }
            return home.appendingPathComponent(path)
        }
        func sessions(_ client:ServiceCard,_ folder:URL,_ depth:Int,_ matches:(URL)->Bool) {
            if let date=latest(folder,depth:depth,now:now,matches:matches) {result.add(client,at:date)}
        }
        for name in ["sessions","archived_sessions"] {
            sessions(.native(.openAI),home.appendingPathComponent(".codex/"+name),4) {
                $0.lastPathComponent.hasPrefix("rollout-") && ($0.pathExtension=="jsonl" || $0.lastPathComponent.hasSuffix(".jsonl.zst"))
            }
        }
        for folder in [home.appendingPathComponent(".claude/projects"),home.appendingPathComponent(".claude/transcripts")] + TokenIndex.claudeDesktopFolders(home) {
            sessions(.native(.claude),folder,3) {$0.pathExtension=="jsonl"}
        }
        sessions(.native(.claude),home.appendingPathComponent(".claude/sessions"),1) {$0.pathExtension=="json"}
        sessions(.native(.gemini),base(".gemini","GEMINI_HOME").appendingPathComponent("tmp"),3,TokenIndex.geminiFile)
        for agDir in [".gemini/antigravity/brain",".gemini/antigravity-ide/brain"] {
            sessions(.native(.antigravity),home.appendingPathComponent(agDir),4) {
                ["transcript.jsonl","transcript_full.jsonl"].contains($0.lastPathComponent) &&
                    $0.deletingLastPathComponent().path.hasSuffix("/.system_generated/logs")
            }
        }
        let grok=base(".grok","GROK_HOME")
        for path in ["sessions","agent-host/sessions"] {
            sessions(.provider(.grok),grok.appendingPathComponent(path),3) {
                ["usage.json","updates.jsonl"].contains($0.lastPathComponent)
            }
        }
        sessions(.provider(.grok),grok.appendingPathComponent("logs"),1) {$0.lastPathComponent=="unified.jsonl"}
        for dir in [base(".kimi-code","KIMI_CODE_HOME"),home.appendingPathComponent(".kimi"),
                    home.appendingPathComponent("Library/Application Support/kimi-desktop/daimon-share/daimon/runtime/kimi-code/home")] {
            sessions(.provider(.kimi),dir.appendingPathComponent("sessions"),6) {$0.lastPathComponent=="wire.jsonl"}
        }
        sessions(.provider(.qwen),home.appendingPathComponent(".qwen/projects"),3) {
            $0.pathExtension=="jsonl" && $0.deletingLastPathComponent().lastPathComponent=="chats"
        }
        sessions(.provider(.deepseek),base(".dsh","DSH_HOME").appendingPathComponent("storages/session_projcache/sessions"),1) {
            $0.pathExtension=="json"
        }
        for dir in LocalUsageIndex.miniHomes(root:home,environment:environment) {
            sessions(.provider(.minimax),dir.appendingPathComponent("v2/sessions"),7) {$0.lastPathComponent=="messages.jsonl"}
        }
        sessions(.provider(.tencent),home.appendingPathComponent(".codebuddy/projects"),6) {$0.pathExtension=="jsonl"}
        sessions(.provider(.tencent),home.appendingPathComponent("Library/Application Support/CodeBuddyExtension/Logs"),6) {$0.pathExtension=="log"}
        for folder in [".workbuddy",".workbuddy-ai","Library/Application Support/WorkBuddy"] {
            let dir=home.appendingPathComponent(folder)
            sessions(.provider(.workbuddy),dir.appendingPathComponent("projects"),6) {$0.pathExtension=="jsonl"}
            sessions(.provider(.workbuddy),dir,1) {$0.lastPathComponent=="workbuddy.db"}
        }
        sessions(.provider(.glm),home.appendingPathComponent(".zcode/projects"),2) {$0.pathExtension=="jsonl"}
        let hermes=base(".hermes","HERMES_HOME")
        sessions(.provider(.hermes),hermes,1) {$0.lastPathComponent=="state.db"}
        sessions(.provider(.hermes),hermes.appendingPathComponent("profiles"),2) {$0.lastPathComponent=="state.db"}
        let claw=base(".openclaw","OPENCLAW_HOME")
        sessions(.provider(.openclaw),claw.appendingPathComponent("agents"),3) {
            $0.pathExtension=="jsonl" && $0.deletingLastPathComponent().lastPathComponent=="sessions"
        }
        sessions(.provider(.openclaw),claw.appendingPathComponent("sessions"),1) {$0.pathExtension=="jsonl"}
        let opencode:URL
        if let raw=environment["OPENCODE_DATA_DIR"],raw.hasPrefix("/"),raw.count>1 {
            opencode=URL(fileURLWithPath:raw,isDirectory:true)
        } else if let xdg=environment["XDG_DATA_HOME"],xdg.hasPrefix("/"),xdg.count>1 {
            opencode=URL(fileURLWithPath:xdg,isDirectory:true).appendingPathComponent("opencode",isDirectory:true)
        } else {
            opencode=home.appendingPathComponent(".local/share/opencode",isDirectory:true)
        }
        sessions(.provider(.opencode),opencode,1) {$0.lastPathComponent=="opencode.db"}
        sessions(.provider(.opencode),opencode.appendingPathComponent("storage/message"),2) {$0.pathExtension=="json"}
        let cursor=base(".cursor","CURSOR_HOME")
        sessions(.provider(.cursor),cursor.appendingPathComponent("projects"),3) {
            $0.pathExtension=="jsonl" && $0.deletingLastPathComponent().lastPathComponent=="agent-transcripts"
        }
        sessions(.provider(.cursor),cursor.appendingPathComponent("chats"),3) {$0.lastPathComponent=="store.db"}
        let copilot=base(".copilot","COPILOT_HOME")
        sessions(.provider(.copilot),copilot.appendingPathComponent("session-state"),2) {$0.lastPathComponent=="events.jsonl"}
        return result
    }

    // Session metadata helps rank recognized clients on first launch. Files
    // left by an uninstalled tool must never create a card on their own.
    private static func latest(_ folder:URL,depth:Int,now:Date,matches:(URL)->Bool) -> Date? {
        var root=stat()
        guard lstat(folder.path,&root)==0,root.st_mode & S_IFMT == S_IFDIR,
              folder.resolvingSymlinksInPath().path==folder.standardizedFileURL.path,
              let iterator=fm.enumerator(at:folder,includingPropertiesForKeys:[],options:[.skipsPackageDescendants])
        else {return nil}
        var latest:Date?, remaining=256
        while remaining>0,let file=iterator.nextObject() as? URL {
            remaining-=1
            var info=stat()
            guard lstat(file.path,&info)==0 else {iterator.skipDescendants();continue}
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                if iterator.level>=depth || ["worktrees","artifacts","attachments","files","images","node_modules","snapshots","chunks",".git"].contains(file.lastPathComponent) {
                    iterator.skipDescendants()
                }
            case S_IFREG:
                guard info.st_size>0,matches(file) else {continue}
                let at=Date(timeIntervalSince1970:Double(info.st_mtimespec.tv_sec))
                guard (-300...30*86400).contains(now.timeIntervalSince(at)) else {continue}
                latest=max(latest ?? .distantPast,min(at,now))
            default:iterator.skipDescendants()
            }
        }
        return latest
    }
}
