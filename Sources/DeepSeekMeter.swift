import Foundation
import Network

// A small, opt-in adapter for native API clients. It has no access to the
// balance key. Requests supply their own key and can only reach DeepSeek.
final class DeepSeekMeter {
    static let authority = "127.0.0.1:48921"
    static let baseURL = "http://" + authority + "/v1"
    static let anthropicURL = "http://" + authority + "/anthropic"
    private let queue = DispatchQueue(label: "local.orbit.deepseek", qos: .utility)
    private var listener: NWListener?
    private var active = [UUID: DeepRelay]()
    private let configuration: URLSessionConfiguration

    init(mockProtocol: URLProtocol.Type? = nil) {
        let config = URLSessionConfiguration.ephemeral
        if let mockProtocol { config.protocolClasses = [mockProtocol] }
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration = config
    }

    func start(requestAlerts:Bool=false, onTask: ((DeepTaskReport)->Void)?=nil, onUsage: @escaping (ProviderEvent) -> Void, onState: @escaping (Bool) -> Void) {
        queue.async { [self] in
            close()
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: 48921)
            parameters.allowLocalEndpointReuse = false
            guard let next = try? NWListener(using: parameters) else {
                DispatchQueue.main.async { onState(false) }; return
            }
            listener = next
            next.stateUpdateHandler = { [weak self, weak next] state in
                guard let self, let next, self.listener === next else { return }
                switch state {
                case .ready: DispatchQueue.main.async { onState(true) }
                case .failed, .waiting, .cancelled:
                    self.close()
                    DispatchQueue.main.async { onState(false) }
                default: break
                }
            }
            next.newConnectionHandler = { [weak self, weak next] client in
                guard let self, let next, self.listener === next,
                      case let .hostPort(.ipv4(address), _) = client.endpoint,
                      address.rawValue == IPv4Address.loopback.rawValue, self.active.count < 8
                else { client.cancel(); return }
                let id = UUID()
                let relay = DeepRelay(client, queue: self.queue, configuration: self.configuration, requestAlerts:requestAlerts,
                                      task: { report in DispatchQueue.main.async { onTask?(report) } },
                                      emit: { event in DispatchQueue.main.async { onUsage(event) } },
                                      done: { [weak self] in self?.active.removeValue(forKey: id) })
                self.active[id] = relay
                relay.start()
            }
            next.start(queue: queue)
        }
    }

    func stop() { queue.async { [self] in close() } }

    private func close() {
        listener?.cancel()
        listener = nil
        let live = active.values
        active.removeAll()
        for relay in live { relay.close() }
    }

    deinit { listener?.cancel() }
}

// One request per connection. Only accept fixed-length, uncompressed JSON.
// Untrusted inbound headers and request targets are never copied wholesale.
struct DeepRequest {
    let request: URLRequest
    let size: Int
    let expectsContinue: Bool
    let taskTag:String?

    init?(_ data: Data) {
        guard data.count <= 32768, data.allSatisfy({ $0 == 9 || $0 == 13 || $0 == 10 || (32...126).contains($0) })
        else { return nil }
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n")
        let fields = lines[0].components(separatedBy: " ")
        guard fields.count == 3, fields[2] == "HTTP/1.1" else { return nil }
        let route: String
        switch (fields[0], fields[1]) {
        case ("POST", "/v1/chat/completions"), ("POST", "/chat/completions"): route = "/chat/completions"
        case ("POST", "/v1/responses"), ("POST", "/responses"): route = "/responses"
        case ("GET", "/v1/models"), ("GET", "/models"): route = "/models"
        case ("POST", "/anthropic/v1/messages"), ("POST", "/anthropic/v1/messages?beta=true"):
            route = "/anthropic/v1/messages"
        default: return nil
        }
        var headers = [String:String]()
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex,
                  !line.contains("\r"), !line.contains("\n") else { return nil }
            let name = line[..<colon].lowercased()
            guard name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }),
                  headers[name] == nil else { return nil }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["host"] == DeepSeekMeter.authority, headers["origin"] == nil,
              headers["transfer-encoding"] == nil, headers["content-encoding"] == nil,
              headers["upgrade"] == nil, headers["proxy-authorization"] == nil,
              headers["expect"] == nil || headers["expect"]?.lowercased() == "100-continue" else { return nil }
        expectsContinue = headers["expect"] != nil

        var output = URLRequest(url: URL(string: "https://api.deepseek.com" + route)!,
                                timeoutInterval: 180)
        output.httpMethod = fields[0]
        if let auth = headers["authorization"] {
            guard auth.prefix(7).lowercased() == "bearer ", DeepSeek.validKey(String(auth.dropFirst(7))),
                  headers["x-api-key"] == nil else { return nil }
            output.setValue(auth, forHTTPHeaderField: "Authorization")
        } else if route.hasPrefix("/anthropic/"), let key = headers["x-api-key"], DeepSeek.validKey(key) {
            output.setValue(key, forHTTPHeaderField: "x-api-key")
        } else { return nil }

        if route.hasPrefix("/anthropic/") {
            for name in ["anthropic-version","anthropic-beta"] {
                output.setValue(headers[name], forHTTPHeaderField: name)
            }
        }
        if fields[0] == "POST" {
            guard let text = headers["content-length"], text.utf8.allSatisfy({ (48...57).contains($0) }),
                  let n = Int(text), (1...32 * 1024 * 1024).contains(n),
                  let content = headers["content-type"]?.components(separatedBy: ";").first,
                  content.lowercased().trimmingCharacters(in: .whitespaces) == "application/json" else { return nil }
            size = n
            output.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else {
            guard headers["content-length"] == nil || headers["content-length"] == "0" else { return nil }
            size = 0
        }
        // This local tag is never copied into the upstream header allowlist.
        taskTag=headers["x-agent-orbit-task"]
        if let tag=taskTag {
            guard size>0,(1...96).contains(tag.utf8.count),tag.utf8.allSatisfy({
                (97...122).contains($0) || (65...90).contains($0) || (48...57).contains($0) || [45,46,95].contains($0)
            }) else {return nil}
        }
        request = output
    }
}

private final class DeepRelay: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let connection: NWConnection, queue: DispatchQueue
    private let configuration: URLSessionConfiguration
    private let emit: (ProviderEvent) -> Void, done: () -> Void
    private let requestAlerts:Bool
    private let report:(DeepTaskReport)->Void
    private var taskTag:String?
    private let requestID=UUID()
    private var parsed: DeepRequest?
    private var incoming = Data()
    private var session: URLSession?
    private var meter: DeepResponse?
    private var sentHeaders = false, closed = false, finishing = false
    private var queuedBytes = 0

    init(_ connection: NWConnection, queue: DispatchQueue, configuration: URLSessionConfiguration, requestAlerts:Bool,
         task: @escaping (DeepTaskReport)->Void, emit: @escaping (ProviderEvent) -> Void, done: @escaping () -> Void) {
        self.connection = connection
        self.queue = queue
        self.configuration = configuration
        self.requestAlerts = requestAlerts
        self.report = task
        self.emit = emit
        self.done = done
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled, .waiting: self?.close()
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 30) { [weak self] in
            if let self, self.session == nil { self.close() }
        }
        receive()
    }

    private func signal(_ state:ProviderTurn.State,usage:ProviderEvent?=nil) {
        guard let tag=taskTag else {return}
        report(DeepTaskReport(tag:tag,request:requestID,at:Date(),state:state,usage:usage))
        if state.ended {taskTag=nil}
    }

    func close() {
        guard !closed else { return }
        signal(.cancelled)
        closed = true
        session?.invalidateAndCancel()
        session = nil
        connection.cancel()
        done()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, eof, error in
            guard let self, !self.closed else { return }
            guard error == nil, let data, !data.isEmpty else { self.close(); return }
            self.incoming.append(data)
            if self.parsed == nil {
                if let delimiter = self.incoming.range(of: Data("\r\n\r\n".utf8)) {
                    guard let header = DeepRequest(self.incoming[..<delimiter.lowerBound]) else {
                        self.reject("400 Bad Request"); return
                    }
                    self.parsed = header
                    self.incoming = Data(self.incoming[delimiter.upperBound...])
                    if header.expectsContinue && self.incoming.count < header.size {
                        self.send(Data("HTTP/1.1 100 Continue\r\n\r\n".utf8))
                    }
                } else if self.incoming.count > 32768 {
                    self.reject("431 Request Header Fields Too Large")
                    return
                }
            }
            if let header = self.parsed, self.incoming.count >= header.size {
                guard self.incoming.count == header.size else { self.reject("400 Bad Request"); return }
                var request = header.request
                if header.size > 0 { request.httpBody = self.incoming }
                self.parsed = nil
                self.incoming = Data()
                self.taskTag=header.taskTag ?? ((header.size>0 && self.requestAlerts) ? "single":nil)
                self.signal(.running)
                self.forward(request, monitorClient: !eof)
            } else if eof { self.close() }
            else { self.receive() }
        }
    }

    private func forward(_ request: URLRequest, monitorClient: Bool) {
        let callbacks = OperationQueue()
        callbacks.maxConcurrentOperationCount = 1
        callbacks.underlyingQueue = queue
        let urlSession = URLSession(configuration: configuration, delegate: self, delegateQueue: callbacks)
        session = urlSession
        urlSession.dataTask(with: request).resume()
        if monitorClient {
            // HTTP/1.1 connections close after this single request. Cancel
            // generation if the client leaves while waiting for the first byte.
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, _, _ in
                guard let self, !self.finishing else { return }
                self.close()
            }
        }
        queue.asyncAfter(deadline: .now() + 1800) { [weak self] in self?.close() }
    }

    private func reject(_ reason: String) {
        signal(.failed)
        let header = "HTTP/1.1 " + reason + "\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
        send(Data(header.utf8), final: true)
    }

    private func send(_ bytes: Data, final: Bool = false) {
        guard !closed, !finishing else { return }
        queuedBytes += bytes.count
        guard queuedBytes <= 16 * 1024 * 1024 else { close(); return }
        finishing = final
        let size = bytes.count
        connection.send(content: bytes, contentContext: final ? .finalMessage : .defaultMessage,
                        isComplete: true, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            self.queuedBytes -= size
            if final || error != nil { self.close() }
        })
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard !closed, let http = response as? HTTPURLResponse,
              (200...599).contains(http.statusCode), !(300...399).contains(http.statusCode)
        else { completionHandler(.cancel); reject("502 Bad Gateway"); return }
        let streaming = http.mimeType?.lowercased() == "text/event-stream"
        if http.statusCode == 200 { meter = DeepResponse(streaming: streaming) }
        let mime = streaming ? "text/event-stream" : "application/json"
        let reason = http.statusCode == 200 ? "OK" : "Response"
        var header = "HTTP/1.1 \(http.statusCode) \(reason)\r\n"
        header += "Content-Type: \(mime)\r\nTransfer-Encoding: chunked\r\n"
        header += "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
        sentHeaders = true
        send(Data(header.utf8))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !closed, !data.isEmpty else { return }
        meter?.receive(data, at: Date())
        var chunk = Data((String(data.count, radix: 16) + "\r\n").utf8)
        chunk.append(data)
        chunk.append(contentsOf: "\r\n".utf8)
        send(chunk)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !closed, !finishing else { return }
        guard sentHeaders else { reject("502 Bad Gateway"); return }
        guard error == nil else { signal(.failed); close(); return }
        let event=meter?.finish(at:Date())
        if let event {emit(event)}
        signal(meter?.requestSucceeded == true ? .done:.failed,usage:event)
        meter = nil
        send(Data("0\r\n\r\n".utf8), final: true)
    }
}
