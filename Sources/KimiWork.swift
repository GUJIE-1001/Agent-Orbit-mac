import Foundation
import Darwin

// Kimi Work is separate from Kimi Code. Only named, timestamped desktop
// events own the outcome. The context gauge is not a turn token counter.
final class KimiWork {
    let file:URL
    private var inode:ino_t?
    private var offset:UInt64=0
    private static let limit=2*1024*1024
    private static let marker=Data("track kimi_work_".utf8)
    private lazy var clock:DateFormatter={
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat="yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    init(home:URL) {
        file=home.appendingPathComponent("Library/Logs/kimi-desktop/main.log").standardizedFileURL
    }

    // On activation or rotation inspect a bounded tail. Later file events
    // consume only appended complete lines, keeping no log text in memory.
    func read(now:Date)->[ProviderTurn] {
        guard file.resolvingSymlinksInPath().path==file.path else {return []}
        let fd=open(file.path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {return []}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? handle.close()}
        var st=stat()
        guard fstat(fd,&st)==0,st.st_mode & S_IFMT == S_IFREG else {return []}
        let size=UInt64(st.st_size)
        if inode != st.st_ino || size<offset {inode=st.st_ino;offset=0}
        guard size>offset else {return []}
        let clipped=size-offset>UInt64(Self.limit)
        let begin=clipped ? size-UInt64(Self.limit):offset
        do {
            try handle.seek(toOffset:begin)
            guard let bytes=try handle.read(upToCount:Int(size-begin)),
                  let end=bytes.lastIndex(of:10) else {return []}
            offset=begin+UInt64(end+1)
            guard bytes.range(of:Self.marker) != nil else {return []}
            let start=clipped ? (bytes.firstIndex(of:10) ?? end)+1:0
            guard start<=end else {return []}
            var turns=[ProviderTurn]()
            for line in bytes[start...end].split(separator:10) where line.count<=65536 && line.range(of:Self.marker) != nil {
                if let event=parse(line,now:now) {turns.append(event)}
            }
            return turns
        } catch {return []}
    }

    private func parse(_ line:Data,now:Date)->ProviderTurn? {
        guard let brace=line.firstIndex(of:123),brace-line.startIndex<128 else {return nil}
        let prefix=String(decoding:line[..<brace],as:UTF8.self).replacingOccurrences(of:"\u{1b}[36m",with:"")
        guard prefix.hasPrefix("["),prefix.dropFirst(24).hasPrefix("] [info]"),
              let at=clock.date(from:String(prefix.dropFirst().prefix(23))),at<=now.addingTimeInterval(2) else {return nil}
        let event=prefix.dropFirst(32).split(whereSeparator:\.isWhitespace)
        guard event.count==3,event[0]=="[VolcanoTracker]",event[1]=="track",
              event[2]=="kimi_work_send_message:" || event[2]=="kimi_work_segment_complete:" else {return nil}
        // The desktop logger replaces some unrelated performance fields
        // with bare <redacted> markers, which are not valid JSON values.
        let body=String(decoding:line[brace...],as:UTF8.self).replacingOccurrences(of:":<redacted>",with:":null")
        guard let record=dict(Data(body.utf8)),let segment=record["segment_id"] as? String,
              let uuid=UUID(uuidString:segment) else {return nil}
        let id="kimi-work:"+uuid.uuidString
        if event[2]=="kimi_work_send_message:" {
            return ProviderTurn(provider:.kimi,id:id,start:at,at:at,state:.running)
        }
        let state:ProviderTurn.State
        switch record["finish_status"] as? String {
        case "success","completed":state = .done
        case "error","failed","failure","timeout":state = .failed
        case "canceled","cancelled","aborted","stopped","interrupted":state = .cancelled
        default:return nil
        }
        func count(_ key:String)->Int? {
            guard let n=record[key] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),
                  let value=n as? Int,(0...1_000_000_000_000).contains(value) else {return nil}
            return value
        }
        let start=count("segment_duration").flatMap{$0<=7*86400*1000 ? at.addingTimeInterval(-Double($0)/1000):nil}
        var total=count("total_tokens")
        if total==nil,record["total_tokens"]==nil || record["total_tokens"] is NSNull,
           let input=count("input_tokens"),let output=count("output_tokens"),input+output<=1_000_000_000_000 {
            total=input+output
        }
        return ProviderTurn(provider:.kimi,id:id,start:start,at:at,state:state,tokens:total)
    }
}
