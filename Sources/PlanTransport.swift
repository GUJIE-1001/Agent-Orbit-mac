import Foundation
import Darwin

// Only these read-only endpoints can receive a key. Never send it to a
// redirected host, a subprocess or an HTTP cache.
enum PlanEndpoint {
    case kimi, minimax, glm, glmStats(Date, Date), glmDetail(Date), deepSeekBalance
    case kimiGlobal, moonshot(Bool), miniPlan(Bool), miniLegacy(Bool), miniWallet(Bool), miniSpend(Bool,Date)
    case glmGlobal, glmWallet(Bool), workBuddy(Bool,Date)

    func request(key: String) throws -> URLRequest {
        guard !key.isEmpty else { throw ProviderFailure.missingKey }
        guard key.utf8.count <= 4096, key.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw ProviderFailure.unauthorized }
        let base: String, authorization: String
        switch self {
        case .deepSeekBalance:
            base = "https://api.deepseek.com/user/balance"
            authorization = "Bearer " + key
        case .kimi:
            base = "https://api.kimi.com/coding/v1/usages"
            authorization = "Bearer " + key
        case .kimiGlobal:
            base = "https://api.kimi.ai/coding/v1/usages"
            authorization = "Bearer " + key
        case .moonshot(let global):
            base = (global ? "https://api.moonshot.ai":"https://api.moonshot.cn") + "/v1/users/me/balance"
            authorization = "Bearer " + key
        case .workBuddy(let global,_):
            base = (global ? "https://www.workbuddy.ai":"https://copilot.tencent.com/v2") + "/billing/meter/get-user-resource"
            authorization = "Bearer " + key
        case .miniPlan(let global),.miniLegacy(let global),.miniWallet(let global),.miniSpend(let global,_):
            let origin = global ? "https://api.minimax.io" : "https://api.minimaxi.com"
            switch self {
            case .miniWallet: base=origin+"/account/query_balance"
            case .miniSpend: base=origin+"/account/amount"
            case .miniLegacy: base=origin+"/v1/api/openplatform/coding_plan/remains"
            default: base=origin+"/v1/token_plan/remains"
            }
            authorization = "Bearer " + key
        case .minimax:
            base = "https://api.minimax.cn/backend/account/token_plan/remains_percent"
            authorization = "Bearer " + key
        case .glm:
            base = "https://open.bigmodel.cn/api/monitor/usage/quota/limit"
            authorization = key
        case .glmGlobal:
            base = "https://api.z.ai/api/monitor/usage/quota/limit"
            authorization = "Bearer " + key
        case .glmWallet(let global):
            base = (global ? "https://api.z.ai":"https://open.bigmodel.cn") + "/api/biz/account/query-customer-account-report"
            authorization = "Bearer " + key
        case .glmStats:
            base = "https://open.bigmodel.cn/api/monitor/usage/model-usage"
            authorization = key
        case .glmDetail:
            base = "https://open.bigmodel.cn/api/monitor/credit-usage/usage-detail"
            authorization = key
        }
        var components = URLComponents(string: base)!
        if case .miniSpend(_,let now) = self {
            let day=PlanTransport.localDate("yyyy-MM-dd").string(from:now)
            components.queryItems = [("aggregate","true"),("page","1"),("limit","10"),("start_date",day),("end_date",day)]
                .map {URLQueryItem(name:$0.0,value:$0.1)}
        }
        if case .glmStats(let from, let to) = self {
            let time = PlanTransport.chinaTime("yyyy-MM-dd HH:mm:ss")
            components.queryItems = [URLQueryItem(name:"startTime",value:time.string(from:from)),
                                     URLQueryItem(name:"endTime",value:time.string(from:to))]
        }
        if case .glmDetail(let day) = self {
            let date = PlanTransport.chinaTime("yyyy-MM-dd").string(from:day)
            components.queryItems = [URLQueryItem(name:"type",value:"1"),
                                     URLQueryItem(name:"startTime",value:date+" 00:00:00"),
                                     URLQueryItem(name:"endTime",value:date+" 23:59:59"),
                                     URLQueryItem(name:"usageType",value:"MODEL")]
        }
        var request = URLRequest(url: components.url!, cachePolicy:.reloadIgnoringLocalCacheData, timeoutInterval:8)
        if case .workBuddy(_,let now) = self {
            // Read-only resource lookup. This API accepts POST with filters.
            let format=PlanTransport.localDate("yyyy-MM-dd HH:mm:ss")
            request.httpMethod="POST"
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            let filters:JSON=["ProductCode":"p_tcaca","PageNumber":1,"PageSize":100,"Status":[0,3],
                "PackageEndTimeRangeBegin":format.string(from:now),
                "PackageEndTimeRangeEnd":format.string(from:now.addingTimeInterval(101*365*86400))]
            request.httpBody=try JSONSerialization.data(withJSONObject:filters)
        }
        request.setValue(authorization, forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.httpShouldHandleCookies = false
        return request
    }
}

// URLSession callbacks are serialized on the delegate queue. Consumers read
// the result only after the terminal callback signals. No caller secrets are
// included in errors, including the body of a server-side error.
private final class PlanHTTP: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let done = DispatchSemaphore(value:0)
    private var bytes = Data()
    private var failure: ProviderFailure?

    func load(_ request: URLRequest) throws -> JSON {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration:config, delegate:self, delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        session.dataTask(with:request).resume()
        guard done.wait(timeout:.now()+11) == .success else { throw ProviderFailure.network }
        if let failure { throw failure }
        guard let json = dict(bytes) else { throw ProviderFailure.invalidResponse }
        return json
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: completionHandler(.allow); return
        case 401,403: failure = .unauthorized
        default: failure = .unavailable
        }
        completionHandler(.cancel)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard bytes.count + data.count <= 1_048_576 else {
            failure = .invalidResponse
            dataTask.cancel()
            return
        }
        bytes.append(data)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error != nil && failure == nil { failure = .network }
        done.signal()
    }
}

enum PlanTransport {
    static func localDate(_ format:String)->DateFormatter {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        f.calendar=Calendar(identifier:.gregorian)
        f.timeZone = .current
        f.dateFormat=format
        return f
    }
    static var chinaCalendar: Calendar {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        return cal
    }
    static func chinaTime(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.calendar = chinaCalendar
        f.timeZone = chinaCalendar.timeZone
        f.dateFormat = format
        return f
    }

    static func get(_ endpoint: PlanEndpoint, key: String) throws -> JSON {
        try PlanHTTP().load(endpoint.request(key:key))
    }

    // Only invoke a known executable from an installation directory. Do not
    // evaluate shell configuration, prompt on stdin, or forward any API keys.
    static func cli(_ name: String, _ arguments: [String]) throws -> JSON {
        guard ["grok","mmx","bl","arkcli","tccli"].contains(name) else { throw ProviderFailure.unsupported }
        let dirs = ["/opt/homebrew/bin","/usr/local/bin",home+"/.local/bin",home+"/.bun/bin",
                    home+"/.npm-global/bin",home+"/.volta/bin",home+"/.grok/bin",home+"/.arkcli/bin"]
        guard let path = dirs.map({ $0 + "/" + name }).first(where:fm.isExecutableFile(atPath:))
        else { throw ProviderFailure.missingCLI }

        let child = Process(), pipe = Pipe()
        child.executableURL = URL(fileURLWithPath:path)
        child.arguments = arguments
        child.currentDirectoryURL = fm.homeDirectoryForCurrentUser
        child.qualityOfService = .utility
        child.environment = ["PATH":(dirs + ["/usr/bin","/bin","/usr/sbin","/sbin"]).joined(separator:":"),
                             "HOME":home, "LANG":"en_US.UTF-8", "NO_COLOR":"1", "CI":"1",
                             "USER":NSUserName(), "TMPDIR":NSTemporaryDirectory(),
                             "NO_UPDATE_NOTIFIER":"1","ARKCLI_NO_UPDATE_NOTIFIER":"1","DO_NOT_TRACK":"1"]
        child.standardOutput = pipe
        child.standardError = FileHandle.nullDevice
        let rpc = name == "grok" && arguments == ["agent","stdio"] ? Pipe() : nil
        if let rpc { child.standardInput = rpc } else { child.standardInput = FileHandle.nullDevice }
        do { try child.run() } catch { throw ProviderFailure.missingCLI }
        defer {
            try? rpc?.fileHandleForWriting.close()
            try? pipe.fileHandleForReading.close()
            if child.isRunning {
                child.terminate()
                DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+1) {
                    if child.isRunning { kill(child.processIdentifier, SIGKILL) }
                }
            }
        }

        // A subprocess may leave the pipe open or keep running after closing
        // stdout. Use the same monotonic deadline for both cases.
        let deadline = DispatchTime.now() + 10
        if let output = rpc?.fileHandleForWriting {
            guard fcntl(output.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { throw ProviderFailure.unavailable }
            try PlanBilling.start(output)
        }
        var billing = PlanBilling()
        var received = 0
        var fd = pollfd(fd:pipe.fileHandleForReading.fileDescriptor, events:Int16(POLLIN), revents:0)
        var bytes = Data(), chunk = [UInt8](repeating:0, count:8192)
        while DispatchTime.now() < deadline {
            let available = poll(&fd,1,100)
            if available == 0 || (available < 0 && errno == EINTR) { continue }
            guard available > 0 else { throw ProviderFailure.unavailable }
            let n = Darwin.read(fd.fd,&chunk,8192)
            if n < 0 && errno == EINTR { continue }
            guard n >= 0 else { throw ProviderFailure.unavailable }
            if n == 0 {
                if rpc != nil { throw ProviderFailure.unavailable }
                while child.isRunning && DispatchTime.now() < deadline { Thread.sleep(forTimeInterval:0.01) }
                guard !child.isRunning, child.terminationStatus == 0 else { throw ProviderFailure.unavailable }
                guard let json = dict(bytes) else { throw ProviderFailure.invalidResponse }
                return json
            }
            received += n
            guard received <= 1_048_576 else { throw ProviderFailure.invalidResponse }
            bytes.append(contentsOf:chunk.prefix(n))
            if let output = rpc?.fileHandleForWriting, let result = try billing.read(&bytes,output) { return result }
        }
        throw ProviderFailure.unavailable
    }
}

// Older Grok Build releases expose account usage only through the billing
// extension. No session is created. Never grant file access or answer calls.
struct PlanBilling {
    private var initialized = false
    static func start(_ output: FileHandle) throws {
        let request = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1","clientCapabilities":{"fs":{"readTextFile":false,"writeTextFile":false},"terminal":false}}}"#
        try output.write(contentsOf:Data((request+"\n").utf8))
    }

    mutating func read(_ bytes: inout Data, _ output: FileHandle) throws -> JSON? {
        while let newline = bytes.firstIndex(of:10) {
            let json = dict(bytes[..<newline])
            bytes.removeSubrange(...newline)
            guard let json, json["jsonrpc"] as? String == "2.0",
                  json["method"] == nil, let id = json["id"] as? Int, id == (initialized ? 2:1) else { continue }
            guard let result = json["result"] as? JSON else { throw ProviderFailure.unavailable }
            if initialized { return result }
            initialized = true
            let request = #"{"jsonrpc":"2.0","id":2,"method":"_x.ai/billing","params":{}}"#
            try output.write(contentsOf:Data((request+"\n").utf8))
        }
        return nil
    }
}
