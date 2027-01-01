import Foundation
import CryptoKit
import Darwin
import zlib

// DeepSeek exports a cost table and a separate amount table. Only the latter
// contains token counts. Never unarchive to disk, log rows, or emit key labels.
enum DeepStatement {
    private static let limit = 32 * 1024 * 1024

    static func parse(_ url: URL) -> [ProviderEvent] {
        let kind = url.pathExtension.lowercased()
        guard url.isFileURL, ["zip","csv"].contains(kind) else { return [] }
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return [] }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size > 0, st.st_size <= limit,
              let data = try? file.read(upToCount: limit + 1), data.count == st.st_size,
              let table = kind == "zip" ? amountTable(data) : data else { return [] }
        return parseCSV(table)
    }

    // Only ordinary single-volume ZIPs with root-level CSVs are supported.
    // Read sizes from the central directory so streamed ZIPs work as well.
    private static func amountTable(_ data: Data) -> Data? {
        guard data.count >= 22 else { return nil }
        func u16(_ i: Int) -> Int { Int(data[i]) | (Int(data[i+1]) << 8) }
        func u32(_ i: Int) -> Int { u16(i) | (u16(i+2) << 16) }
        let tail = max(0, data.count - 65557)..<data.count
        guard let end = data.range(of: Data([80,75,5,6]), options: .backwards, in: tail)?.lowerBound,
              end + 22 <= data.count, end + 22 + u16(end+20) == data.count, u32(end+4) == 0,
              u16(end+8) == u16(end+10), (1...8).contains(u16(end+10)) else { return nil }
        let directory = u32(end+16)
        guard directory + u32(end+12) == end else { return nil }
        var p = directory
        var amount: (range: Range<Int>, size: Int, method: Int, crc: Int)?
        var entries = Set<String>()
        for _ in 0..<u16(end+10) {
            guard p + 46 <= end, u32(p) == 0x02014b50 else { return nil }
            let flags = u16(p+8), method = u16(p+10), compressed = u32(p+20), size = u32(p+24)
            let nameSize = u16(p+28), local = u32(p+42), fileType = u16(p+40) & 0xf000
            let next = p + 46 + nameSize + u16(p+30) + u16(p+32)
            guard flags & 0x2041 == 0, method == 0 || method == 8,
                  fileType == 0 || fileType == 0x8000, u16(p+34) == 0, size <= limit,
                  (1...160).contains(nameSize), next <= end, local + 30 <= directory,
                  u32(local) == 0x04034b50, u16(local+6) == flags, u16(local+8) == method,
                  u16(local+26) == nameSize else { return nil }
            let start = local + 30 + nameSize + u16(local+28)
            guard start + compressed <= directory else { return nil }
            let nameBytes = data[p+46..<p+46+nameSize]
            guard nameBytes.elementsEqual(data[local+30..<local+30+nameSize]),
                  let name = String(data: nameBytes, encoding: .ascii)?.lowercased(),
                  name.range(of: #"^(?:amount|cost)(?:[-_][a-z0-9_-]+)?\.csv$"#, options: .regularExpression) != nil,
                  entries.insert(name).inserted else { return nil }
            if name.hasPrefix("amount") {
                guard amount == nil, size > 0, compressed > 0 else { return nil }
                amount = (start..<start+compressed, size, method, u32(p+16))
            }
            p = next
        }
        guard p == end, let amount else { return nil }
        var table = data.subdata(in: amount.range)
        if amount.method == 8 {
            var stream = z_stream()
            guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
            else { return nil }
            defer { inflateEnd(&stream) }
            var output = Data(count: amount.size + 1)
            let valid = table.withUnsafeMutableBytes { (input: UnsafeMutableRawBufferPointer) in
                output.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
                    stream.next_in = input.bindMemory(to: UInt8.self).baseAddress
                    stream.avail_in = uInt(input.count)
                    stream.next_out = buffer.bindMemory(to: UInt8.self).baseAddress
                    stream.avail_out = uInt(buffer.count)
                    return inflate(&stream, Z_FINISH) == Z_STREAM_END &&
                           stream.total_out == amount.size && stream.avail_in == 0
                }
            }
            guard valid else { return nil }
            output.removeLast()
            table = output
        }
        let checksum = table.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count)) }
        guard table.count == amount.size, Int(checksum) == amount.crc else { return nil }
        return table
    }

    private struct Period {
        let day: String, localDay: Date
        let hour: String?, instant: Date
        var id: String { hour.map { "statement:h:" + day + ":" + $0 } ?? ("statement:d:" + day) }

        init?(_ start: String, _ end: String?) {
            // Daily rows describe the calendar date printed on the invoice.
            // Hourly rows represent real instants, including the UTC offset.
            let parts = start.prefix(10).split(separator:"-")
            guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
                  (2000...2100).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
            var calendar = Calendar(identifier:.gregorian)
            calendar.timeZone = .current
            guard let date = calendar.date(from: DateComponents(year:y,month:m,day:d)),
                  calendar.component(.day, from:date) == d else { return nil }
            day = String(format:"%04d-%02d-%02d",y,m,d)
            localDay = date
            if let end {
                guard start.hasPrefix(day+"T"), let begin = unix(start), let stop = unix(end) else { return nil }
                let span = stop.timeIntervalSince(begin)
                if (3599...3600).contains(span) {
                    hour = String(start.dropFirst(11).prefix(2))
                    instant = begin
                    return
                }
                guard (82799...90000).contains(span) else { return nil }
            } else if start.count > 10 { return nil }
            hour = nil
            instant = date
        }
    }

    private struct Counts {
        var hit = 0, miss = 0, output = 0
        var total: Int { hit + miss + output }
        mutating func add(_ other: Counts) {
            hit += other.hit; miss += other.miss; output += other.output
        }
        func event(_ id: String, _ date: Date) -> ProviderEvent {
            let input = hit + miss
            return ProviderEvent(id:id, date:date, total:total, input:input, output:output,
                                 hit:input > 0 ? hit:nil, miss:input > 0 ? miss:nil)
        }
    }

    private static func parseCSV(_ data: Data) -> [ProviderEvent] {
        var csv = Reader(data:data)
        guard let header = csv.next(), Set(header).count == header.count,
              let type = header.firstIndex(of:"type"), let amount = header.firstIndex(of:"amount"),
              let start = header.firstIndex(of:"start_time_iso") ?? header.firstIndex(of:"utc_date") else { return [] }
        let end = header.firstIndex(of:"end_time_iso")
        guard (header[start] == "start_time_iso") == (end != nil) else { return [] }
        var periods = [String:Period](), counts = [String:Counts]()
        var daily = Set<String>(), seen = Set<SHA256.Digest>()
        var n = 0
        while !csv.empty {
            let offset = csv.index
            guard let row = csv.next() else { return [] }
            if row == [""] { continue }
            n += 1
            guard n <= 200_000, row.count == header.count else { return [] }
            let field = row[type]
            guard ["input_cache_hit_tokens","input_cache_miss_tokens","output_tokens"].contains(field)
            else { continue } // request_count, function_call and prices are not tokens.
            let digits = row[amount].split(separator:".",omittingEmptySubsequences:false)
            guard digits.count == 1 || (digits.count == 2 && !digits[1].isEmpty && digits[1].allSatisfy({$0=="0"})),
                  let value = Int(digits[0]), (0...1_000_000_000_000).contains(value) else { return [] }
            if value == 0 { continue }
            var last = csv.index
            while last > offset && (data[last-1] == 10 || data[last-1] == 13) { last -= 1 }
            guard seen.insert(SHA256.hash(data:data[offset..<last])).inserted else { continue }
            let from = row[start], to = end.map { row[$0] }
            guard from.utf8.count <= 40, (to?.utf8.count ?? 0) <= 40 else { return [] }
            let key = from + "|" + (to ?? "")
            guard let period = periods[key] ?? Period(from,to) else { return [] }
            periods[key] = period
            guard periods.count <= 10_000 else { return [] }
            if period.hour == nil { daily.insert(period.day) }
            switch field {
            case "input_cache_hit_tokens": counts[key, default:Counts()].hit += value
            case "input_cache_miss_tokens": counts[key, default:Counts()].miss += value
            default: counts[key, default:Counts()].output += value
            }
        }
        // Never mix a daily subtotal with its constituent hours. When a file
        // includes both granularities, roll other days up for a coherent chart.
        var totals = [String:Counts](), dates = [String:Date]()
        for (key,period) in periods {
            if period.hour != nil && daily.contains(period.day) { continue }
            let id = daily.isEmpty ? period.id : "statement:d:" + period.day
            let date = daily.isEmpty ? period.instant : period.localDay
            guard dates[id] == nil || dates[id] == date else { return [] }
            dates[id] = date
            totals[id, default:Counts()].add(counts[key]!)
        }
        let events = totals.map { $0.value.event($0.key, dates[$0.key]!) }
        guard events.allSatisfy({ $0.usable }) else { return [] }
        return events.sorted { $0.date < $1.date }
    }

    // UTF-8 CSV with an optional BOM, quoted commas, escaped quotes, CRLF
    // and embedded line breaks. Retain at most one bounded record at a time.
    private struct Reader {
        let data: Data
        var index: Int
        var empty: Bool { index >= data.count }
        init(data: Data) { self.data = data; index = data.starts(with:[239,187,191]) ? 3:0 }

        mutating func next() -> [String]? {
            guard !empty else { return nil }
            let start = index
            var fields = [String]()
            repeat {
                guard fields.count < 64 else { return nil }
                let quoted = !empty && data[index] == 34
                if quoted { index += 1 }
                var bytes = [UInt8](), complete = !quoted
                while !empty {
                    let b = data[index]
                    if index - start > 65536 { return nil }
                    if b == 34 {
                        guard quoted else { return nil }
                        index += 1
                        if empty || data[index] != 34 { complete = true; break }
                    } else if !quoted && (b == 44 || b == 13 || b == 10) { break }
                    bytes.append(b)
                    index += 1
                }
                guard complete, let text = String(bytes:bytes,encoding:.utf8) else { return nil }
                fields.append(text.trimmingCharacters(in:.whitespaces))
                if empty { return fields }
                let separator = data[index]
                index += 1
                if separator == 13 || separator == 10 {
                    if separator == 13 && !empty && data[index] == 10 { index += 1 }
                    return fields
                }
                guard separator == 44 else { return nil }
            } while true
        }
    }
}
