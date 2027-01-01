import Foundation
import Darwin

// The native host exists only while Chrome is connected. Each request opens
// a local stream just long enough for a single bounded result.
enum BridgeError:String,Error {
    case offline,network,format,signin,limited,busy,account,timeout

}
enum BridgeOutput {
    case ok(Quota)
    case error(BridgeError,TimeInterval?)
}

struct UsageSocket {
    var path=home+"/Library/Application Support/Agent Island/usage.sock"
    var present:Bool {
        var info=stat()
        return lstat(path,&info)==0 && (info.st_mode & S_IFMT) == S_IFSOCK &&
            info.st_uid==getuid() && (info.st_mode & 0o077)==0
    }
    func transact(_ byte:UInt8,_ id:UInt32,reveal:UUID?=nil) throws -> JSON {
        guard present else {throw BridgeError.offline}
        var name=sockaddr_un()
        let bytes=path.utf8CString
        guard bytes.count<=MemoryLayout.size(ofValue:name.sun_path) else {throw BridgeError.offline}
        name.sun_family=sa_family_t(AF_UNIX)
        let size=socklen_t(bytes.count+1)
        name.sun_len=UInt8(size)
        withUnsafeMutableBytes(of:&name.sun_path) { $0.copyBytes(from:bytes.map{UInt8(bitPattern:$0)}) }
        let fd=socket(AF_UNIX,SOCK_STREAM,0)
        guard fd>=0 else {throw BridgeError.offline}
        defer {close(fd)}
        var enabled:Int32=1
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&enabled,socklen_t(MemoryLayout<Int32>.size))
        var tv=timeval(tv_sec:byte==80 ? 2:21,tv_usec:0)
        setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&tv,socklen_t(MemoryLayout<timeval>.size))
        tv.tv_sec=1
        setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&tv,socklen_t(MemoryLayout<timeval>.size))
        let status=withUnsafePointer(to:&name){ p in
            p.withMemoryRebound(to:sockaddr.self,capacity:1){Darwin.connect(fd,$0,size)}
        }
        guard status==0 else {throw BridgeError.offline}
        var peer:uid_t=0,group:gid_t=0
        guard getpeereid(fd,&peer,&group)==0,peer==getuid() else {throw BridgeError.offline}
        var packet=Data([byte])
        var nonce=id.littleEndian
        withUnsafeBytes(of:&nonce){packet.append(contentsOf:$0)}
        if let reveal,byte==82 {packet.append(contentsOf:reveal.uuidString.lowercased().utf8)}
        let written=packet.withUnsafeBytes{Darwin.write(fd,$0.baseAddress,packet.count)}
        guard written==packet.count else {throw BridgeError.offline}
        let limit=1024
        var data=Data(),buffer=[UInt8](repeating:0,count:1024)
        repeat {
            let count=Darwin.read(fd,&buffer,1024)
            if count==0 {break}
            if count<0 && errno==EINTR {continue}
            guard count>0 else {throw BridgeError.timeout}
            data.append(contentsOf:buffer.prefix(count))
        } while data.count<=limit
        guard !data.isEmpty,data.count<=limit,let obj=dict(data) else {throw BridgeError.format}
        return obj
    }
    func reveal(_ key:UUID)->Bool {
        let id=UInt32.random(in:1...UInt32.max)
        guard let value=try? transact(82,id,reveal:key),value["id"] as? UInt32==id else {return false}
        return value["visible"] as? Bool == true
    }
    func ping()->Bool { (try? transact(80,0)["ready"] as? Bool) == true }
    func fetch()->BridgeOutput {
        let id=UInt32.random(in:1...UInt32.max)
        do {
            let raw=try transact(81,id)
            guard raw["id"] as? UInt32 == id else {return .error(.format,nil)}
            return Self.parse(raw)
        } catch {return .error(error as? BridgeError ?? .network,nil)}
    }
    static func parse(_ raw:JSON,now:Date=Date())->BridgeOutput {
        if let status=raw["error"] as? String {
            let cooldown=(raw["retry"] as? NSNumber).map {max(3,min(86400,$0.doubleValue))}
            return .error(BridgeError(rawValue:status) ?? .format,cooldown)
        }
        func limit(_ name:String,_ duration:Int)->WindowLimit? {
            guard let n=raw[name] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),
                  n.doubleValue==Double(n.intValue),(0...100).contains(n.intValue),
                  let reset=unix(raw[name+"Reset"]), reset>now,
                  reset.timeIntervalSince(now)<Double(duration*60+7200) else {return nil}
            return WindowLimit(left:n.intValue,reset:reset,minutes:duration)
        }
        let p=limit("session",300),w=limit("week",10080)
        let plan=GeminiBasis.plan(raw["plan"] as? String)
        guard p != nil || w != nil || plan != nil else {return .error(.format,nil)}
        var q=Quota(primary:p,week:w,date:now,plan:plan,live:true)
        if let tag=raw["googleTag"] as? String,tag.utf8.count==81,tag.dropFirst(36).first==":",
           UUID(uuidString:String(tag.prefix(36))) != nil,Data(base64Encoded:String(tag.suffix(44)))?.count==32 {
            q.googleTag=tag
        }
        return .ok(q)
    }
    static func consistent(_ incoming:Quota,with native:Quota?)->Bool {
        guard let a=incoming.second,let b=native?.second else {return true}
        return abs(a.reset.timeIntervalSince(b.reset))<180
    }
}

// One timer, suspended entirely between tasks. Input consists only of opaque
// job identifiers. No title, prompt, or task result is passed to the link.
final class UsageSync {
    private var schedule=UsageSchedule()
    private var clock:Timer?
    private var armed:Date?
    private let queue=DispatchQueue(label:"local.island.usage",qos:.utility)
    private let socket:UsageSocket
    init(socket:UsageSocket=UsageSocket()){self.socket=socket}
    private(set) var querying=false
    private var error:BridgeError?
    private(set) var connected=false
    var reference:(()->Quota?)?
    var report:((Quota?,BridgeError?,UsageSchedule.Trigger)->Void)?
    var onState:(()->Void)?
    var enabled:Bool {!defaults.bool(forKey:"disableGeminiBridge")}
    func checkConnection(){
        guard enabled,!querying else {return}
        queue.async { [weak self] in
            guard let self=self else {return}
            let ok=self.socket.ping()
            DispatchQueue.main.async {
                if self.connected != ok || (ok && self.error == .offline) {
                    self.connected=ok
                    if ok && self.error == .offline {self.error=nil}
                    self.onState?()
                }
            }
        }
    }
    func update(_ jobs:[Job],_ ends:[ResultEvent]){
        guard enabled else {return}
        let active=Set(jobs.filter{$0.agent == .gemini}.map(\.id))
        let ended=Set(ends.filter{$0.job.agent == .gemini}.map{$0.job.id})
        if active==schedule.running && ended.isEmpty {return}
        schedule.update(active:active,ended:ended,now:Date())
        arm()
    }
    func manual(){
        guard enabled,!querying else {return}
        schedule.request(now:Date())
        arm()
    }
    private func arm(){
        guard !querying else {return}
        if armed==schedule.next {return}
        clock?.invalidate()
        clock=nil;armed=nil
        guard let d=schedule.next else {return}
        armed=d
        let t=Timer(timeInterval:max(0.01,d.timeIntervalSinceNow),repeats:false){[weak self] _ in
            self?.clock=nil
            self?.armed=nil
            self?.query()
        }
        t.tolerance=0.16
        RunLoop.main.add(t,forMode:.common)
        clock=t
    }
    private func query(){
        guard enabled,!querying else {return}
        guard let reason=schedule.take(now:Date()) else {arm();return}
        querying=true
        if reason == .manual {onState?()}
        queue.async{[weak self] in
            guard let self=self else {return}
            let out=self.socket.fetch()
            DispatchQueue.main.async {
                self.querying=false
                let received:Quota?
                var delay:Double?
                switch out {
                case let .ok(x):
                    self.connected=true
                    if UsageSocket.consistent(x,with:self.reference?()) {
                        self.error=nil
                        received=x
                    } else {self.error = .account;received=nil;delay=180}
                case let .error(problem,retry):
                    self.connected=problem != .offline
                    self.error=problem
                    delay=retry
                    received=nil
                }
                self.schedule.report(success:self.error==nil,now:Date(),retryAfter:delay)
                self.report?(received,self.error,reason)
                self.arm()
            }
        }
    }
}
