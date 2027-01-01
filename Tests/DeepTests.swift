import Foundation

enum DeepTests {
    static func run() {
        let now = Date()
        func object(_ s: String) -> JSON { dict(Data(s.utf8))! }
        let balance = DeepSeek.parseBalance(object(#"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"101.01","topped_up_balance":"100.01","granted_balance":"1.00"}]}"#))
        precondition(balance?.balance == 101.01 && balance?.granted == 1 && balance?.toppedUp == 100.01)
        precondition(balance?.currency == "CNY" && balance?.available == true && balance?.windows.isEmpty == true)
        let empty = DeepSeek.parseBalance(object(#"{"is_available":false,"balance_infos":[{"currency":"USD","total_balance":"0"}]}"#))
        precondition(empty?.balance == 0 && empty?.available == false)
        precondition(DeepSeek.parseBalance(object(#"{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"NaN"}]}"#)) == nil)
        precondition(DeepSeek.parseBalance(object(#"{"is_available":1,"balance_infos":[{"currency":"CNY","total_balance":"0"}]}"#)) == nil)
        precondition(!DeepSeek.validKey("untrusted\r\nheader"))

        let chat = #"{"id":"test-only-chat-id","model":"deepseek-flash","usage":{"prompt_tokens":50,"completion_tokens":12,"total_tokens":62,"prompt_cache_hit_tokens":40,"prompt_cache_miss_tokens":10}}"#
        let row = DeepSeek.parseUsage(object(chat), date: now)!
        precondition(!row.id.contains("test-only-chat-id") && row.total == 62 && row.hit == 40 && row.miss == 10)
        precondition(row.input == 50 && row.output == 12 && row.model == "deepseek-flash")
        let blank = #"{"id":"other","usage":{"prompt_tokens":50,"completion_tokens":0}}"#
        let unknown = DeepSeek.parseUsage(object(blank), date: now)!
        precondition(unknown.hit == nil && unknown.miss == nil)
        let inconsistent = chat.replacingOccurrences(of: "40", with: "60")
        let mismatch = DeepSeek.parseUsage(object(inconsistent), date: now)!
        precondition(mismatch.hit == nil && mismatch.miss == nil)
        precondition(DeepSeek.parseUsage(object(chat.replacingOccurrences(of: "62", with: "false")), date: now) == nil)
        precondition(DeepSeek.parseUsage(object(chat.replacingOccurrences(of: "50", with: "-50")), date: now) == nil)
        let alt = #"{"id":"alt","usage":{"prompt_tokens":6,"completion_tokens":7,"prompt_tokens_details":{"cached_tokens":0}}}"#
        let uncached = DeepSeek.parseUsage(object(alt), date: now)!
        precondition(uncached.hit == 0 && uncached.miss == 6)

        func decode(_ text: String, streaming: Bool = true) -> ProviderEvent? {
            var response = DeepResponse(streaming: streaming)
            for byte in text.utf8 { response.receive(Data([byte]), at: now) }
            return response.finish(at: now)
        }
        let sse = ": keepalive\r\ndata: {\"id\":\"chunk\",\"usage\":null}\n\n" +
            "data: " + chat + "\r\n\r\ndata: " + chat + "\n\n"
        precondition(decode(sse) == nil)
        precondition(decode(sse + "data: [DONE]\r\n\r\n") == row)
        precondition(decode(chat, streaming: false) == row)
        let responses = #"{"type":"response.completed","response":{"id":"resp_123","usage":{"input_tokens":120,"input_tokens_details":{"cached_tokens":60},"output_tokens":5,"total_tokens":125}}}"#
        let r = decode("event: response.completed\ndata: " + responses + "\n\n")!
        precondition(r.input == 120 && r.hit == 60 && r.miss == 60 && r.output == 5 && r.total == 125)
        let messages = """
        data: {"type":"message_start","message":{"id":"msg_demo","model":"deepseek-flash","usage":{"input_tokens":30,"output_tokens":1}}}

        data: {"type":"message_delta","usage":{"input_tokens":30,"cache_read_input_tokens":70,"cache_creation_input_tokens":0,"output_tokens":9}}

        """
        precondition(decode(messages) == nil)
        let m = decode(messages + "\ndata: {\"type\":\"message_stop\"}\n")!
        precondition(m.input == 100 && m.output == 9 && m.total == 109 && m.hit == 70 && m.miss == 30)
        let split = """
        data: {"type":"message_start","message":{"id":"msg_split","usage":{"input_tokens":11,"cache_read_input_tokens":89,"output_tokens":1}}}
        data: {"type":"message_delta","usage":{"output_tokens":22}}
        data: {"type":"message_stop"}
        """
        let splitUsage=decode(split)
        precondition(splitUsage?.total==122 && splitUsage?.hit==89 && splitUsage?.miss==11)

        let head = "POST /v1/chat/completions HTTP/1.1\r\nHost: " + DeepSeekMeter.authority +
            "\r\nAuthorization: Bearer synthetic-only\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: 42"
        func parse(_ s: String) -> DeepRequest? { DeepRequest(Data(s.utf8)) }
        let request = parse(head)!
        precondition(request.request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
        precondition(request.size == 42 && request.request.value(forHTTPHeaderField:"Authorization") == "Bearer synthetic-only")
        let tagged=parse(head+"\r\nX-Agent-Orbit-Task: single")!
        precondition(request.taskTag==nil && tagged.taskTag=="single")
        precondition(tagged.request.value(forHTTPHeaderField:"X-Agent-Orbit-Task")==nil)
        precondition(parse(head+"\r\nX-Agent-Orbit-Task: task.with-dash_9")?.taskTag=="task.with-dash_9")
        precondition(parse(head+"\r\nX-Agent-Orbit-Task: not a task id")==nil)
        var tasks=DeepTasks()
        func hook(_ state:ProviderTurn.State,_ count:Int?=nil)->ProviderTurn {
            tasks.correlate(ProviderTurn(provider:.deepseek,id:"batch",start:nil,at:now,state:state,tokens:count))
        }
        func requestReport(_ event:ProviderEvent?) {
            let id=UUID()
            precondition(tasks.record(.init(tag:"batch",request:id,at:now,state:.running))==nil)
            precondition(tasks.record(.init(tag:"batch",request:id,at:now,state:.done,usage:event))==nil)
        }
        _=hook(.running)
        requestReport(row)
        requestReport(row)
        _=hook(.permission)
        _=hook(.running)
        requestReport(r)
        precondition(hook(.done).tokens==187)
        _=hook(.running)
        requestReport(row)
        requestReport(nil)
        precondition(hook(.done).tokens==nil)
        _=hook(.running)
        requestReport(row)
        precondition(hook(.done,825).tokens==825)
        let id=UUID()
        precondition(tasks.record(.init(tag:"single",request:id,at:now,state:.running))?.state == .running)
        precondition(tasks.record(.init(tag:"single",request:id,at:now,state:.failed))?.state == .failed)
        precondition(tasks.record(.init(tag:"single",request:id,at:now,state:.done,usage:row))==nil)
        print("PASS DeepSeek tagged requests, stripped local IDs, grouped usage, deduplication, manual totals and missing data")
        for bad in ["\r\nTransfer-Encoding: chunked", "\r\nContent-Length: 64", "\r\nOrigin: https://example.invalid",
                    "\r\nUpgrade: websocket", "\r\nX-API-Key: extra", "\r\nHost: another.invalid"] {
            precondition(parse(head + bad) == nil)
        }
        for path in ["/v1/chat/completions?next=1","/user/balance","/v1/../secret","https://example.invalid"] {
            precondition(parse(head.replacingOccurrences(of:"/v1/chat/completions", with:path)) == nil)
        }
        precondition(parse(head.replacingOccurrences(of:DeepSeekMeter.authority, with:"localhost")) == nil)
        precondition(parse(head.replacingOccurrences(of:"Authorization:", with:"x-other:")) == nil)
        precondition(parse(head.replacingOccurrences(of:"Length: 42", with:"Length: 900000000")) == nil)
        let messagesHead = head.replacingOccurrences(of:"/v1/chat/completions", with:"/anthropic/v1/messages?beta=true")
                               .replacingOccurrences(of:"Authorization: Bearer", with:"x-api-key:")
        precondition(parse(messagesHead)?.request.url?.path == "/anthropic/v1/messages")
        precondition(parse(messagesHead)?.request.value(forHTTPHeaderField:"x-api-key") == "synthetic-only")
        precondition(parse(head.replacingOccurrences(of:"/chat/completions", with:"/responses"))?.request.url?.path == "/responses")
        print("PASS DeepSeek balances, per-response cache usage, fragmented and interrupted streams, bounded local routes")
        if CommandLine.arguments.contains("--relay") { probe() }
    }
}

// Optional live loopback test. Only run with --relay. The upstream transport
// is an in-process fixture. No account, external server or stored key is used.
private final class DeepMockProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        precondition(request.value(forHTTPHeaderField:"Authorization") == "Bearer synthetic")
        if request.url?.absoluteString=="https://api.deepseek.com/responses" {
            let error=HTTPURLResponse(url:request.url!,statusCode:429,httpVersion:"HTTP/1.1",headerFields:["Content-Type":"application/json"])!
            client!.urlProtocol(self,didReceive:error,cacheStoragePolicy:.notAllowed)
            client!.urlProtocol(self,didLoad:Data(#"{"error":{"code":"rate_limit"}}"#.utf8))
            client!.urlProtocolDidFinishLoading(self)
            return
        }
        precondition(request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
        precondition(request.value(forHTTPHeaderField:"X-Agent-Orbit-Task")==nil)
        let response = HTTPURLResponse(url: request.url!,statusCode:200,httpVersion:"HTTP/1.1",
                                       headerFields:["Content-Type":"text/event-stream; charset=utf-8"])!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self, didLoad: Data("data: {\"usage\":null}\n\n".utf8))
        let json = #"{"id":"chunk","usage":{"prompt_tokens":100,"completion_tokens":10,"prompt_cache_hit_tokens":88,"prompt_cache_miss_tokens":12}}"#
        client!.urlProtocol(self, didLoad: Data(("data: " + json + "\n\ndata: [DONE]\n\n").utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private extension DeepTests {
    static func probe() {
        final class Result: @unchecked Sendable {
            var received = false, conflict = false, checked = 0
            var reports=[DeepTaskReport]()
        }
        let meter = DeepSeekMeter(mockProtocol:DeepMockProtocol.self)
        let other = DeepSeekMeter(mockProtocol:DeepMockProtocol.self)
        let state = Result()
        meter.start(requestAlerts:true,onTask:{ report in
            precondition(Thread.isMainThread)
            state.reports.append(report)
        },onUsage:{ r in
            precondition(r.input == 100 && r.output == 10 && r.hit == 88 && r.miss == 12)
            state.checked += 1
        }, onState:{ ready in
            precondition(ready, "Loopback port unavailable. Stop an existing relay before this test.")
            other.start(onUsage:{_ in fatalError()}, onState:{ r in
                precondition(!r)
                state.conflict = true
            })
            var request = URLRequest(url:URL(string:DeepSeekMeter.baseURL + "/chat/completions")!)
            request.httpMethod = "POST"
            request.setValue("Bearer synthetic", forHTTPHeaderField:"Authorization")
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.setValue("single",forHTTPHeaderField:"X-Agent-Orbit-Task")
            request.httpBody = Data("{}".utf8)
            URLSession.shared.dataTask(with:request) { data,response,error in
                precondition(error == nil && (response as? HTTPURLResponse)?.statusCode == 200)
                precondition(String(decoding:data!,as:UTF8.self).hasSuffix("[DONE]\n\n"))
                var rejected=URLRequest(url:URL(string:DeepSeekMeter.baseURL+"/responses")!)
                rejected.httpMethod="POST"
                rejected.setValue("Bearer synthetic",forHTTPHeaderField:"Authorization")
                rejected.setValue("application/json",forHTTPHeaderField:"Content-Type")
                rejected.httpBody=Data("{}".utf8)
                URLSession.shared.dataTask(with:rejected) { _,reply,problem in
                    precondition(problem==nil && (reply as? HTTPURLResponse)?.statusCode==429)
                    DispatchQueue.main.async {state.received=true}
                }.resume()
            }.resume()
        })
        let until = Date(timeIntervalSinceNow:5)
        while Date() < until && !(state.received && state.checked == 1 && state.conflict) {
            RunLoop.main.run(until: Date(timeIntervalSinceNow:0.1))
        }
        meter.stop()
        other.stop()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.1))
        precondition(state.received && state.checked == 1 && state.conflict)
        precondition(state.reports.map(\.state)==[.running,.done,.running,.failed] && state.reports[1].usage?.total==110)
        precondition(state.reports[0].request==state.reports[1].request && state.reports[1].tag=="single")
        precondition(state.reports[2].request==state.reports[3].request && state.reports[3].usage==nil && state.reports[3].tag=="single")
        print("PASS DeepSeek loopback listener, fixed simulated upstream, SSE forwarding, one usage event and conflict handling")
    }
}
