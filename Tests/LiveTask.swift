import Foundation

// Opt-in end-to-end check. Only synthetic task IDs are given to the Swift
// scheduler. Three read-only queries go through the installed Chrome extension.
// No client window, prompt, event log or stored preferences are modified.
@main
struct LiveTask {
    static func main() {
        let args=CommandLine.arguments
        let socket:UsageSocket
        if let n=args.firstIndex(of:"--socket"),args.indices.contains(n+1) {
            socket=UsageSocket(path:args[n+1])
        } else if args.contains("--read") {
            socket=UsageSocket()
        } else {print("Requires --socket <fixture> or explicit --read for Chrome");exit(2)}
        guard socket.ping() else {
            print("No connected host")
            exit(2)
        }
        let sync = UsageSync(socket:socket)
        let start=Date()
        let job=Job(id:"synthetic",agent:.gemini,title:"",start:start)
        let expected:[UsageSchedule.Trigger]=[.start,.periodic,.finish]
        var hits=0
        sync.report={ q,e,reason in
            guard hits<expected.count,reason==expected[hits] else {
                print("unexpected refresh",reason.rawValue);exit(3)
            }
            guard let q=q,let session=q.first,let week=q.second else {
                print("missing quota",reason.rawValue,e?.rawValue ?? "incomplete");exit(4)
            }
            hits += 1
            print(String(format:"%.2fs",-start.timeIntervalSinceNow),reason.rawValue,
                  session.left,week.left,Int(session.reset.timeIntervalSince1970),Int(week.reset.timeIntervalSince1970))
            fflush(stdout)
            if reason == .finish {
                DispatchQueue.main.asyncAfter(deadline:.now()+9){
                    guard hits==3,!sync.querying else {exit(5)}
                    print("PASS start, periodic, finish, then idle")
                    exit(0)
                }
            }
        }
        sync.update([job],[])
        DispatchQueue.main.asyncAfter(deadline:.now()+10.5){
            sync.update([], [ResultEvent(job:job,end:.done,at:Date())])
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+43){print("timeout");exit(6)}
        RunLoop.main.run()
    }
}
