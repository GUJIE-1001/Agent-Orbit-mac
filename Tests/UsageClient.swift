import Foundation

@main
struct UsageClientTest {
    static func main(){
        let args=CommandLine.arguments
        var link=UsageSocket()
        if let n=args.firstIndex(of:"--socket"),args.indices.contains(n+1) {link.path=args[n+1]}
        guard link.ping() else {print("offline");exit(2)}
        print("Chrome native link ready")
        if args.contains("--read") {
            switch link.fetch(){
            case let .ok(q):
                print("plan",q.plan ?? "-", "left",q.first?.left ?? -1,q.second?.left ?? -1,
                      "resets",Int(q.first?.reset.timeIntervalSince1970 ?? 0),Int(q.second?.reset.timeIntervalSince1970 ?? 0))
            case let .error(e,retry):print("read status",e.rawValue,retry ?? 0);exit(3)
            }
        }
        let date=Date()
        let invalid:[JSON]=[["session":-3,"sessionReset":date.timeIntervalSince1970+600],
                            ["week":false,"weekReset":date.timeIntervalSince1970+1200],
                            ["session":75,"sessionReset":date.timeIntervalSince1970-1],
                            ["session":200,"sessionReset":date.timeIntervalSince1970+60]]
        for x in invalid {
            guard case .error=UsageSocket.parse(x,now:date) else {fatalError("accepted corrupt record")}
        }
        for plan in ["Pro","Ultra 5×","Ultra 20×","Ultra","Free","Plus","Upgrade to Pro"] {
            let item:JSON=["week":70,"weekReset":date.timeIntervalSince1970+600,"plan":plan]
            guard case let .ok(value)=UsageSocket.parse(item,now:date),value.plan==(plan.hasPrefix("Upgrade") ? nil:plan)
                else {fatalError("subscription parsing")}
        }
        let tag="59798a28-d106-49ad-9a4c-fea296a54070:JbWBrIA4OtOgy+yPDjARJF7LyTU3zrGZGGOmaAn+dfU="
        for value in [tag,"tester@example.invalid","",String(repeating:"0",count:81)] {
            guard case let .ok(q)=UsageSocket.parse(["plan":"Pro","googleTag":value]),
                  q.googleTag==(value==tag ? tag:nil) else {fatalError("Google tag validation")}
        }
        print("PASS validation")
    }
}
