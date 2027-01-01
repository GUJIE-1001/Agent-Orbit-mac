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

Providers
  grok deepseek kimi minimax glm qwen doubao tencent baidu

Use a unique task ID for every job. Send running again to resume.
Use only opaque IDs of 1–96 ASCII letters, digits, dots, dashes or underscores.
Do not pass commands, prompts or credentials.
"""
let args=Array(CommandLine.arguments.dropFirst())
if args==["--help"] || args==["-h"] {print(help);exit(0)}
guard (3...4).contains(args.count),["grok","deepseek","kimi","minimax","glm","qwen","doubao","tencent","baidu"].contains(args[0]),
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
#if ORBIT_TASK_TEST
guard let name=ProcessInfo.processInfo.environment["ORBIT_TASK_TEST_PORT"],
      name.hasPrefix("local.clearlove.AgentIsland.task.test.") else {fail("Missing test port.",64)}
#else
let name="local.clearlove.AgentIsland.task.v1.\(getuid())"
#endif
guard let remote=CFMessagePortCreateRemote(nil,name as CFString) else {fail("Start Agent Orbit before reporting a task.",69)}
let payload=Data(args.joined(separator:"\t").utf8)
var reply:Unmanaged<CFData>?
let result=CFMessagePortSendRequest(remote,1,payload as CFData,1,2,CFRunLoopMode.defaultMode.rawValue,&reply)
let response=reply?.takeRetainedValue()
guard result==kCFMessagePortSuccess,let response else {fail("No response from Agent Orbit.",75)}
guard CFDataGetLength(response)==1,(response as Data)==Data([1]) else {
    fail("Agent Orbit declined this update. Check that the service and task reporting are enabled.",77)
}
