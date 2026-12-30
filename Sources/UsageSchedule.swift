import Foundation

// All Gemini tasks share one usage meter. Dates allow coalescing a burst of
// completions and covering a task that begins and ends in a single log read.
struct UsageSchedule {
    enum Trigger:String {case start,periodic,finish,manual}
    private(set) var running=Set<String>()
    private(set) var regular:Date?
    private(set) var completion:Date?
    private(set) var manual:Date?
    private(set) var lastAttempt:Date?
    private(set) var delayUntil=Date.distantPast
    private var lastEnded=[String:Date]()
    private var failures=0
    private var newRun=false
    private var startOfRun:Date?
    let interval:TimeInterval=8
    let finishDelay:TimeInterval=2
    private let gap:TimeInterval=3
    var next:Date? {
        guard let due=[regular,completion,manual].compactMap({$0}).min() else {return nil}
        return max(due,max(delayUntil,lastAttempt?.addingTimeInterval(gap) ?? .distantPast))
    }
    mutating func update(active:Set<String>,ended:Set<String>,now:Date) {
        lastEnded=lastEnded.filter{now.timeIntervalSince($0.value)<3600}
        let finished=ended.union(running.subtracting(active)).filter{lastEnded[$0]==nil}
        for id in finished {lastEnded[id]=now}
        if !finished.isEmpty && completion == nil {completion=now.addingTimeInterval(finishDelay)}
        if active.isEmpty {
            regular=nil;startOfRun=nil;newRun=false
        } else if running.isEmpty || !active.isSubset(of:running) && regular==nil {
            newRun=true;startOfRun=now
            regular=now.addingTimeInterval(0.35)
        }
        running=active
    }
    mutating func request(now:Date) {manual=now}
    mutating func take(now:Date)->Trigger? {
        guard let due=next,now>=due else {return nil}
        let cause:Trigger
        if let end=completion,end<=now {cause = .finish;completion=nil}
        else if manual != nil {cause = .manual}
        else {cause = newRun ? .start:.periodic}
        manual=nil;lastAttempt=now;newRun=false
        if !running.isEmpty,let since=startOfRun {
            let age=now.timeIntervalSince(since)
            // Bound requests if a client crashes mid-stream and fails to log an end.
            let seconds:TimeInterval=age>1800 ? 120:age>600 ? 30:interval
            regular=now.addingTimeInterval(seconds)
        } else {regular=nil}
        return cause
    }
    mutating func report(success:Bool,now:Date,retryAfter:TimeInterval?=nil) {
        if success {failures=0;delayUntil = .distantPast;return}
        failures=min(failures+1,6)
        let backoff=retryAfter ?? min(180,8*pow(2,Double(failures-1)))
        delayUntil=now.addingTimeInterval(max(gap,backoff))
    }
}
