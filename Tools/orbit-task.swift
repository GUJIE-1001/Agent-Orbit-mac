import Foundation
import CoreFoundation

// Standalone client. The application validates every byte again and determines
// whether this service has been enabled for task reporting.
private func fail(_ message:String,_ code:Int32)->Never {
    FileHandle.standardError.write(Data((message+"\n").utf8))
    exit(code)
}
private func valid(_ id:String)->Bool {
    guard (1...96).contains(id.utf8.count),id.utf8.allSatisfy({
        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45,46,95].contains($0)
    }) else {return false}
    let value=id.lowercased()
    return !["sk-","xai-","ghp_","github_pat_","akia","aiza","xoxb-","xoxp-","eyj"].contains(where:{value.hasPrefix($0)})
}
let help="""
Usage
  orbit-task <provider> <task_id> running|done|failed|cancelled [total_tokens]
  orbit-task <provider> <task_id> permission|question [request_id]
  orbit-task <source> <task_id> permission|question --wait [--title "..."] [--options "A|B"] [--timeout 120]

Providers / Sources
  grok deepseek kimi minimax glm qwen doubao tencent baidu hermes openclaw opencode cursor copilot
  claude codex gemini antigravity (supported for --wait interactive prompts)

Use a unique task ID for every job. Send running again to resume.
Use only opaque IDs of 1–96 ASCII letters, digits, dots, dashes or underscores.
Do not pass commands, prompts or credentials.
"""
let allArgs=Array(CommandLine.arguments.dropFirst())
if allArgs==["--help"] || allArgs==["-h"] {print(help);exit(0)}

let providers:Set<String>=["grok","deepseek","kimi","minimax","glm","qwen","doubao","tencent","baidu",
                           "hermes","openclaw","opencode","cursor","copilot"]
let interactiveSources=providers.union(["claude","codex","chatgpt","openai","gemini","antigravity","agy"])

#if ORBIT_TASK_TEST
guard let name=ProcessInfo.processInfo.environment["ORBIT_TASK_TEST_PORT"],
      name.hasPrefix("local.clearlove.AgentIsland.task.test.") else {fail("Missing test port.",64)}
#else
let name="local.clearlove.AgentIsland.task.v1.\(getuid())"
#endif

if allArgs.contains("--wait") {
    guard allArgs.count>=3,interactiveSources.contains(allArgs[0].lowercased()),valid(allArgs[1]),
          ["permission","question"].contains(allArgs[2]) else {fail(help,64)}
    var title="",options=[String](),timeout=120.0
    var i=3
    while i<allArgs.count {
        switch allArgs[i] {
        case "--wait":i+=1
        case "--title":
            guard i+1<allArgs.count else {fail(help,64)}
            title=allArgs[i+1];i+=2
        case "--options":
            guard i+1<allArgs.count else {fail(help,64)}
            options=allArgs[i+1].split(separator:"|").map{String($0).trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}
            i+=2
        case "--timeout":
            guard i+1<allArgs.count,let sec=Double(allArgs[i+1]),sec>=1,sec<=180 else {fail(help,64)}
            timeout=sec;i+=2
        default:
            if valid(allArgs[i]) {i+=1} else {fail(help,64)}
        }
    }
    guard let remote=CFMessagePortCreateRemote(nil,name as CFString) else {fail("Start Agent Orbit before requesting a decision.",69)}
    let id=UUID().uuidString.lowercased()
    var body:[String:Any]=["id":id,"source":allArgs[0].lowercased(),"kind":allArgs[2],"title":title]
    if !options.isEmpty {body["options"]=Array(options.prefix(3))}
    guard let payload=try? JSONSerialization.data(withJSONObject:body),payload.count<=1024 else {fail("Prompt payload too large.",64)}
    var reply:Unmanaged<CFData>?
    let res=CFMessagePortSendRequest(remote,4,payload as CFData,1,2,CFRunLoopMode.defaultMode.rawValue,&reply)
    let ack=reply?.takeRetainedValue()
    guard res==kCFMessagePortSuccess,let ack,(ack as Data)==Data([1]) else {
        fail("Agent Orbit declined this interactive request.",77)
    }
    let deadline=Date().addingTimeInterval(timeout)
    let idData=Data(id.utf8) as CFData
    while Date()<deadline {
        var pollReply:Unmanaged<CFData>?
        let pollRes=CFMessagePortSendRequest(remote,5,idData,1,2,CFRunLoopMode.defaultMode.rawValue,&pollReply)
        if pollRes != kCFMessagePortSuccess {fail("Lost connection to Agent Orbit.",75)}
        if let raw=pollReply?.takeRetainedValue() as Data?,
           let obj=(try? JSONSerialization.jsonObject(with:raw)) as? [String:Any],
           let status=obj["status"] as? String {
            if status=="resolved" {
                FileHandle.standardOutput.write(raw+Data([10]))
                exit(0)
            }
            if status=="unknown" {
                fail("Interactive prompt expired or was cancelled.",78)
            }
        }
        usleep(250_000)
    }
    var cancelReply:Unmanaged<CFData>?
    _=CFMessagePortSendRequest(remote,6,idData,1,1,CFRunLoopMode.defaultMode.rawValue,&cancelReply)
    fail("Timed out waiting for user decision.",78)
}

let args=allArgs
guard (3...4).contains(args.count),providers.contains(args[0]),
      valid(args[1]),["running","permission","question","done","failed","cancelled"].contains(args[2]) else {fail(help,64)}
if args.count==4 {
    let value=args[3]
    if args[2]=="permission" || args[2]=="question" {
        guard valid(value) else {fail(help,64)}
    } else {
        guard value.utf8.count<=13,value.utf8.allSatisfy({(48...57).contains($0)}),
              let n=Int(value),n<=1_000_000_000_000 else {fail(help,64)}
    }
}
guard let remote=CFMessagePortCreateRemote(nil,name as CFString) else {fail("Start Agent Orbit before reporting a task.",69)}
let payload=Data(args.joined(separator:"\t").utf8)
var reply:Unmanaged<CFData>?
let result=CFMessagePortSendRequest(remote,1,payload as CFData,1,2,CFRunLoopMode.defaultMode.rawValue,&reply)
let response=reply?.takeRetainedValue()
guard result==kCFMessagePortSuccess,let response else {fail("No response from Agent Orbit.",75)}
guard CFDataGetLength(response)==1,(response as Data)==Data([1]) else {
    fail("Agent Orbit declined this update. Check that the service and task reporting are enabled.",77)
}
