import Foundation

enum DeepSeek {
    static func validKey(_ key: String) -> Bool {
        (1...2048).contains(key.utf8.count) &&
        key.utf8.allSatisfy { (33...126).contains($0) }
    }

    // Only on a background queue. This key is never used by the local relay.
    static func fetch(key: String) throws -> ProviderReading {
        let raw = try PlanTransport.get(.deepSeekBalance, key: key)
        guard let reading = parseBalance(raw) else { throw ProviderFailure.invalidResponse }
        return reading
    }

    static func parseBalance(_ raw: JSON) -> ProviderReading? {
        guard let rows = raw["balance_infos"] as? [JSON],
              let flag = raw["is_available"] as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID()
        else { return nil }
        func amount(_ field: Any?) -> Double? {
            guard let text = field as? String, text.utf8.count <= 32,
                  text.range(of: #"^-?[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
                  let value = Double(text), value.isFinite else { return nil }
            return value
        }
        // Never add amounts denominated in different currencies.
        var first: ProviderReading?
        for row in rows {
            guard let currency = row["currency"] as? String, ["CNY", "USD"].contains(currency),
                  let balance = amount(row["total_balance"]) else { continue }
            let reading = ProviderReading(plan: "API", balance: balance, currency: currency,
                                          granted: amount(row["granted_balance"]),
                                          toppedUp: amount(row["topped_up_balance"]),
                                          available: flag.boolValue)
            if balance > 0 { return reading }
            if first == nil { first = reading }
        }
        return first
    }

    private static func count(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let value = number as? Int, (0...1_000_000_000).contains(value) else { return nil }
        return value
    }

    // Chat Completions and Responses report inclusive input. In the Messages
    // protocol input_tokens excludes cache reads and writes. Keep missing cache
    // readings nil so an unmeasured request cannot dilute a hit rate.
    static func parseUsage(_ obj: JSON, date: Date) -> ProviderEvent? {
        let kind = obj["type"] as? String
        if let kind, kind.hasPrefix("response.") {
            guard ["response.completed","response.incomplete"].contains(kind),
                  let response = obj["response"] as? JSON,
                  response["type"] == nil else { return nil }
            return parseUsage(response, date: date)
        }
        guard kind != "message_start", obj["status"] as? String != "failed",
              let id = obj["id"] as? String, (1...512).contains(id.utf8.count),
              let usage = obj["usage"] as? JSON else { return nil }
        var input: Int, output: Int
        var hit: Int?, miss: Int?
        if usage["prompt_tokens"] != nil {
            guard let p = count(usage["prompt_tokens"]), let c = count(usage["completion_tokens"])
            else { return nil }
            input = p; output = c
            let details = usage["prompt_tokens_details"] as? JSON
            hit = count(usage["prompt_cache_hit_tokens"] ?? details?["cached_tokens"])
            miss = count(usage["prompt_cache_miss_tokens"])
        } else {
            guard let p = count(usage["input_tokens"]), let c = count(usage["output_tokens"])
            else { return nil }
            input = p; output = c
            if usage["cache_read_input_tokens"] != nil || usage["cache_creation_input_tokens"] != nil {
                guard let reads = count(usage["cache_read_input_tokens"]),
                      let writes = count(usage["cache_creation_input_tokens"] ?? 0) else { return nil }
                input += reads + writes
                hit = reads; miss = p + writes
            } else {
                hit = count((usage["input_tokens_details"] as? JSON)?["cached_tokens"])
            }
        }
        guard input + output > 0, usage["total_tokens"] == nil || count(usage["total_tokens"]) == input + output
        else { return nil }
        if let hits = hit, miss == nil { miss = input - hits }
        if let misses = miss, hit == nil { hit = input - misses }
        if let hits = hit, let misses = miss, (hits < 0 || misses < 0 || hits + misses != input) {
            hit = nil; miss = nil
        }
        let eventID = ProviderEvent.deepID(id)
        let model = (obj["model"] as? String).flatMap {
            $0.utf8.count <= 80 && $0.range(of: #"^(deepseek|claude)-[A-Za-z0-9._-]+$"#,
                                             options: .regularExpression) != nil ? $0 : nil
        }
        return ProviderEvent(id: eventID, date: date, total: input + output,
                             input: input, output: output, hit: hit, miss: miss, model: model)
    }
}

// Buffer only one SSE line at a time. Never sum provisional or repeated
// snapshots. A response without a terminal event is incomplete.
struct DeepResponse {
    let streaming: Bool
    private var buffer = Data()
    private var pending: ProviderEvent?
    private var messageID: String?
    private var messageModel: String?
    private var messageInput = JSON()
    private var complete = false
    private var invalid = false
    private var incomplete = false
    var requestSucceeded:Bool {complete && !invalid && !incomplete}

    init(streaming: Bool) { self.streaming = streaming }

    mutating func receive(_ data: Data, at date: Date) {
        guard !invalid, !complete else { return }
        var cursor = data.startIndex
        while cursor < data.endIndex {
            let end = streaming ? (data[cursor...].firstIndex(of: 10) ?? data.endIndex) : data.endIndex
            guard buffer.count + end - cursor <= 16 * 1024 * 1024 else {
                invalid = true; buffer = Data(); return
            }
            buffer.append(data[cursor..<end])
            if end == data.endIndex { break }
            let line = buffer
            buffer = Data()
            accept(line, at: date)
            if complete || invalid { break }
            cursor = end + 1
        }
    }

    private mutating func accept(_ line: Data, at date: Date) {
        guard line.starts(with: "data:".utf8) else { return }
        let data = line.dropFirst(5).drop(while: { $0 == 32 || $0 == 9 })
        if data.elementsEqual("[DONE]".utf8) || data.elementsEqual("[DONE]\r".utf8) {
            complete = true; return
        }
        guard var raw = dict(data) else { return }
        switch raw["type"] as? String {
        case "message_start":
            let message = raw["message"] as? JSON
            messageID = message?["id"] as? String
            messageModel = message?["model"] as? String
            // Some Messages streams only send input usage with message_start.
            // Keep the input counters, never a provisional output count.
            let initial = message?["usage"] as? JSON
            for name in ["input_tokens","cache_read_input_tokens","cache_creation_input_tokens"] {
                messageInput[name] = initial?[name] as? NSNumber
            }
        case "message_delta":
            guard let delta=raw["usage"] as? JSON else {return}
            raw["usage"]=messageInput.merging(delta,uniquingKeysWith:{_,last in last})
            raw["id"] = messageID
            raw["model"] = messageModel
            pending = DeepSeek.parseUsage(raw, date: date)
        case "message_stop": complete = true
        case "response.completed", "response.incomplete":
            incomplete=raw["type"] as? String=="response.incomplete"
            pending = DeepSeek.parseUsage(raw, date: date)
            complete = true
        case "error", "response.failed": invalid = true
        default:
            if raw["error"] is JSON { invalid = true }
            if raw["usage"] is JSON { pending = DeepSeek.parseUsage(raw, date: date) }
        }
    }

    mutating func finish(at date: Date) -> ProviderEvent? {
        if streaming {
            if !complete && !invalid { accept(buffer, at: date) }
            return complete && !invalid ? pending : nil
        }
        guard !invalid, let raw = dict(buffer),raw["error"] as? JSON == nil else { return nil }
        let status=raw["status"] as? String
        complete=status=="completed" || (status==nil && (raw["choices"] is [JSON] || raw["type"] as? String=="message" || raw["usage"] is JSON))
        return DeepSeek.parseUsage(raw, date: date)
    }
}
