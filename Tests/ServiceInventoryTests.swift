import Foundation

enum ServiceInventoryTests {
    private static func order() {
        let list=ServiceList(),hub=ProviderHub(),now=Date()
        let live:Set<ServiceCard>=[.native(.openAI),.native(.gemini),.native(.claude)]
        let history:Set<ServiceCard>=[.provider(.kimi),.provider(.deepseek)]
        list.inventory=ServiceInventory(native:[.openAI,.gemini,.claude],providers:[.kimi,.deepseek])
        list.used(.provider(.deepseek),at:now)
        list.used(.provider(.kimi),at:now.addingTimeInterval(-1))
        list.used(.native(.openAI),at:now.addingTimeInterval(-120))
        list.refresh(hub,running:live.union(history),working:[:])
        precondition(Array(list.visible)==[.provider(.deepseek),.provider(.kimi),.native(.openAI)])
        list.refresh(hub,running:live,working:[:])
        precondition(Set(list.visible)==live && Set(list.cards.suffix(2))==history)
        list.activated(.native(.gemini))
        list.refresh(hub,running:live,working:[:])
        precondition(list.cards.first == .native(.gemini))
        let cli:[ServiceCard:Date]=[.provider(.kimi):now.addingTimeInterval(-600)]
        list.refresh(hub,running:live,working:cli)
        precondition(list.cards.first == .provider(.kimi))
        list.frozen=true
        list.start=2
        let prior=list.cards
        list.refresh(hub,running:live,working:[:])
        precondition(list.cards==prior && list.start==2)
        list.openHome()
        list.refresh(hub,running:live,working:[:])
        precondition(Set(list.visible)==live && list.start==0)
        list.refresh(hub,running:[],working:[:])
        precondition(Array(list.visible)==[.provider(.deepseek),.provider(.kimi),.native(.openAI)])
        list.inventory=ServiceInventory(native:[.gemini],providers:[.kimi])
        list.refresh(hub,running:[.native(.gemini)],working:[:])
        precondition(list.cards==[.native(.gemini),.provider(.kimi)])
        print("PASS live clients outrank exited history, respect CLI jobs, preserve scrolling and reorder on reopen")
    }

    static func run() {
        order()
        let home=URL(fileURLWithPath:fm.currentDirectoryPath)
            .appendingPathComponent("build/.inventory-"+UUID().uuidString)
        let apps=home.appendingPathComponent("Applications"),bin=home.appendingPathComponent("bin")
        let marker=home.appendingPathComponent("unexpected-execution")
        let script="#!/bin/sh\ntouch '\(marker.path)'\n"
        defer {try? fm.removeItem(at:home)}
        @discardableResult func save(_ path:String,_ content:String="{}",executable:Bool=false)->URL {
            let file=home.appendingPathComponent(path)
            try! fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try! Data(content.utf8).write(to:file)
            if executable {try! fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:file.path)}
            return file
        }
        func fakeApp(_ name:String,_ bundle:String) -> URL {
            let folder="Applications/\(name).app"
            let info=["CFBundleExecutable":"fixture","CFBundlePackageType":"APPL","CFBundleIdentifier":bundle]
            let data=try! PropertyListSerialization.data(fromPropertyList:info,format:.xml,options:0)
            save(folder+"/Contents/Info.plist",String(decoding:data,as:UTF8.self))
            save(folder+"/Contents/MacOS/fixture",script,executable:true)
            return home.appendingPathComponent(folder)
        }
        func scan()->ServiceInventory {
            ServiceInventory.detect(home:home,appRoots:[apps],bins:[bin])
        }
        precondition(scan()==ServiceInventory())
        save(".claude/projects/unrelated.txt")
        save(".grok/sessions/work/usage.json","")
        save(".kimi/sessions/a/wire.jsonl","")
        save(".qwen/projects/z/other.jsonl")
        save(".zcode/cli/db/db.sqlite")
        save(".minimax/v2/sqlite/runtime-state.sqlite")
        let stale=save(".codex/sessions/2024/01/01/rollout-old.jsonl")
        try! fm.setAttributes([.modificationDate:Date().addingTimeInterval(-90*86400)],ofItemAtPath:stale.path)
        save("Applications/Gemini.app/leftover")
        save("bin/kimi",script)
        for name in ["tccli","arkcli","bl","dsh","node","python3"] {save("bin/"+name,script,executable:true)}
        try! fm.createSymbolicLink(at:home.appendingPathComponent(".qwen/projects/z/chats"),
                                  withDestinationURL:home.appendingPathComponent(".codex/sessions"))
        let otherApp=fakeApp("Chrome","fake.browser")
        precondition(scan()==ServiceInventory())
        let custom=fakeApp("Renamed",Agent.openAI.bundle)
        _=fakeApp("豆包","example.provider")
        precondition(scan()==ServiceInventory(providers:[.doubao]))
        let running=ServiceInventory.detect(home:home,known:[custom,otherApp],
                running:[(Agent.claude.bundle,"Another name"),(nil,"千问"),(nil,"Grok Helper"),(nil,"Safari")])
        precondition(running==ServiceInventory(native:[.openAI,.claude],providers:[.qwen]))
        save("bin/agy",script,executable:true)
        let code=save("packages/kimi",script,executable:true)
        try! fm.createSymbolicLink(at:bin.appendingPathComponent("kimi-code"),withDestinationURL:code)
        precondition(scan()==ServiceInventory(native:[.antigravity],providers:[.doubao,.kimi]))
        try! fm.removeItem(at:code)
        precondition(scan().providers==[.doubao])
        save(".kimi-code/sessions/ws/abc/agents/main/wire.jsonl")
        save(".grok/agent-host/sessions/work/abc/updates.jsonl")
        save(".minimax/v2/sessions/abc/messages.jsonl")
        save(".zcode/projects/test/a.jsonl")
        save(".qwen/projects/abc/chats/session.jsonl")
        save(".dsh/storages/session_projcache/sessions/a.json")
        save(".codex/sessions/2026/12/31/rollout-new.jsonl")
        save(".claude/projects/demo/session.jsonl")
        save(".gemini/tmp/demo/chats/session-a.json")
        save(".gemini/antigravity/brain/demo/.system_generated/logs/transcript.jsonl")
        let activity=ServiceInventory.detect(home:home)
        precondition(activity.native.isEmpty && activity.providers.isEmpty)
        precondition(Set(activity.nativeActivity.keys)==Set(Agent.allCases))
        precondition(Set(activity.providerActivity.keys)==[.kimi,.minimax,.glm,.grok,.qwen,.deepseek])
        precondition(scan().native==[.antigravity] && scan().providers==[.doubao])
        save(".workbuddy/projects/demo/session.jsonl")
        save(".mavis-dev/v2/sessions/a/messages.jsonl")
        precondition(scan().providerActivity[.workbuddy] != nil && !scan().providers.contains(.workbuddy))
        _=fakeApp("CodeBuddy","example.buddy")
        precondition(scan().providers==[.doubao,.tencent])
        let hidden=ServiceInventory.detect(home:home,running:[(nil,"Kimi Work"),(nil,"WorkBuddy")])
        precondition(hidden.providers==[.kimi,.workbuddy])
        save(".hermes/state.db")
        save(".openclaw/agents/main/sessions/s1.jsonl")
        save(".local/share/opencode/opencode.db")
        save(".cursor/projects/p/agent-transcripts/a.jsonl")
        save(".copilot/session-state/s1/events.jsonl")
        save("bin/hermes",script,executable:true)
        save("bin/openclaw",script,executable:true)
        save("bin/opencode",script,executable:true)
        save("bin/copilot",script,executable:true)
        let extra=scan()
        precondition([ProviderID.hermes,.openclaw,.opencode,.copilot].allSatisfy{extra.providers.contains($0)})
        precondition([ProviderID.hermes,.openclaw,.opencode,.cursor,.copilot].allSatisfy{extra.providerActivity[$0] != nil})
        precondition(!fm.fileExists(atPath:marker.path))
        print("PASS local app, CLI and recent session discovery without launching tools or counting stale directories")
    }
}
