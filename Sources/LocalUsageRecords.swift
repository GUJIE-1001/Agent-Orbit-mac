import Foundation
import CryptoKit
import SQLite3

extension LocalUsageIndex {
    private static func count(_ value:Any?) -> Int? {
        guard let number=value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let n=number as? Int, (0...1_000_000_000_000).contains(n) else {return nil}
        return n
    }

    private static func modelName(_ raw:Any?) -> String? {
        guard let text=raw as? String, text.utf8.count<=120, !text.hasPrefix("/"),
              let name=text.split(separator:"/").last, name.utf8.count<=80,
              !name.lowercased().hasPrefix("sk-"),
              name.allSatisfy({ $0.isLetter || $0.isNumber || "-_.:".contains($0) }) else {return nil}
        return String(name)
    }

    // Some tools record uncached prompt, cache hits and cache writes as
    // disjoint buckets. Others include both cache buckets in the prompt.
    static func event(_ source:String, id:Any?, at:Any?, model:Any?, input:Any?, output:Any?,
                      read:Any?, write:Any?=nil, disjoint:Bool=false) -> ProviderEvent? {
        guard let date=unix(at), let prompt=count(input), let completion=count(output) else {return nil}
        let cached=count(read), created=count(write)
        if read != nil && cached==nil || write != nil && created==nil {return nil}
        let inclusive=prompt+(disjoint ? (cached ?? 0)+(created ?? 0) : 0)
        guard (cached ?? 0)<=inclusive else {return nil}
        let model=modelName(model)
        // Older Kimi events and Grok's usage.json lack durable per-turn IDs.
        // Copies preserve the original subsecond timestamp and usage tuple.
        let key:String
        if let stable=id as? String, !stable.isEmpty, stable.utf8.count<=256 {
            key=stable
        } else {
            key="\(date.timeIntervalSince1970.bitPattern):\(model ?? ""):\(inclusive):\(completion):\(cached ?? -1)"
        }
        let digest=Data(SHA256.hash(data:Data(key.utf8)).prefix(16)).base64EncodedString()
        let event=ProviderEvent(id:"local:"+source+":"+digest,date:date,total:inclusive+completion,
                                input:inclusive,output:completion,hit:cached,miss:cached.map{inclusive-$0},model:model)
        return event.usable ? event:nil
    }

    static func grokTurn(_ turn:JSON)->ProviderEvent? {
        let end=turn["endedAt"] ?? turn["ended_at"] ?? turn["completedAt"] ?? turn["completed_at"]
        return event("grok",id:turn["turnId"] ?? turn["turn_id"],at:end ?? turn["startedAt"] ?? turn["started_at"],
                     model:turn["primaryModelId"],input:turn["inputTokens"],output:turn["outputTokens"],read:turn["cachedReadTokens"])
    }

    static func grokUsage(_ file:JSON,capture:LocalFactCapture?=nil)->[ProviderEvent] {
        var rows=[ProviderEvent](),seen=Set<String>()
        var counted=ProviderBucket()
        var workspace=ProjectLocation()
        if capture != nil {
            workspace.update(file)
            if let session=file["session"] as? JSON {workspace.update(session)}
        }
        for turn in file["turns"] as? [JSON] ?? [] {
            guard let row=grokTurn(turn),seen.insert(row.id).inserted else {continue}
            rows.append(row)
            capture?.record(row,row:turn,workspace:workspace)
            counted.add(row)
        }
        // Agent Host sometimes retains only a partial list of turns.
        // Only reconcile the non-overlapping remainder, never context gauges.
        guard let session=file["session"] as? JSON,
              let i=count(session["inputTokens"]),i>=counted.input,
              let o=count(session["outputTokens"]),o>=counted.output else {return rows}
        let at=file["updatedAt"] ?? file["updated_at"] ?? session["updatedAt"] ?? session["updated_at"]
        var hit:Int?
        if let h=count(session["cachedReadTokens"]),counted.measured==rows.count,
           h>=counted.cache.hit,h-counted.cache.hit<=i-counted.input {hit=h-counted.cache.hit}
        if let delta=event("grok-session",id:file["sessionId"],at:at,model:session["primaryModelId"],
                           input:i-counted.input,output:o-counted.output,read:hit) {
            rows.append(delta)
            capture?.record(delta,path:workspace.path,start:nil,end:nil,write:nil,root:workspace.root)
        }
        return rows
    }

    static func grokInference(_ row:JSON)->ProviderEvent? {
        guard row["msg"] as? String=="shell.turn.inference_done",
              let sid=row["sid"] as? String,!sid.isEmpty,sid.utf8.count<=128,
              let time=unix(row["ts"]),let ctx=row["ctx"] as? JSON else {return nil}
        let key="\(sid):\(time.timeIntervalSince1970.bitPattern):\(count(ctx["loop_index"]) ?? 1)"
        return event("grok",id:key,at:row["ts"],model:ctx["model"],
                     input:ctx["prompt_tokens"],output:ctx["completion_tokens"],read:ctx["cached_prompt_tokens"])
    }

    // Providers can report input/output with cache and reasoning already
    // included. When a total is supplied it takes precedence over defaults.
    static func measured(_ source:String,id:Any?,at:Any?,model:Any?,input:Any?,output:Any?,
                         read:Any?,write:Any?,reasoning:Any?,total:Any?,separate:Bool)->ProviderEvent? {
        guard let i=count(input),let o=count(output) else {return nil}
        let cache=(count(read) ?? 0)+(count(write) ?? 0),thought=count(reasoning) ?? 0
        if (reasoning != nil && count(reasoning)==nil) || (total != nil && count(total)==nil) {return nil}
        var inCount=i,outCount=o
        if let n=count(total),n>0 {
            let extra=n-i-o
            if extra != 0 {
                if extra==cache+thought {inCount+=cache;outCount+=thought}
                else if extra==cache && extra != thought {inCount+=cache}
                else if extra==thought && extra != cache {outCount+=thought}
                else {return nil}
            }
        } else if separate {inCount+=cache;outCount+=thought}
        return event(source,id:id,at:at,model:model,input:inCount,output:outCount,read:read,write:write)
    }

    // CodeBuddy IDE has two local timestamp formats. Its copied log sinks
    // can differ by milliseconds, but agree on the agent, second and usage.
    static func buddyReport(_ line:Data)->ProviderEvent? {
        guard line.count<=65536 else {return nil}
        let text=String(decoding:line,as:UTF8.self)
        guard let report=text.range(of:"[AgentReporter]"),
              let marker=text.range(of:"Agent execution successful with usage:"),
              report.upperBound<marker.lowerBound,let end=text.lastIndex(of:"}"),end>marker.upperBound else {return nil}
        let id=text[report.upperBound..<marker.lowerBound].trimmingCharacters(in:.whitespaces)
        guard id.hasPrefix("["),id.hasSuffix("]"),(3...128).contains(id.utf8.count),
              let usage=dict(Data(text[marker.upperBound...end].utf8)) else {return nil}
        let prefix=text[..<report.lowerBound].drop(while:{$0=="["}).prefix(while:{$0 != "]" && $0 != "["})
        let parts=prefix.split(whereSeparator:{!$0.isNumber}).compactMap{Int($0)}
        guard (6...7).contains(parts.count),(2000...2100).contains(parts[0]),(1...12).contains(parts[1]),
              (1...31).contains(parts[2]),parts[3]<24,parts[4]<60,parts[5]<60 else {return nil}
        let fields=DateComponents(year:parts[0],month:parts[1],day:parts[2],
                                  hour:parts[3],minute:parts[4],second:parts[5])
        guard let date=Calendar(identifier:.gregorian).date(from:fields) else {return nil}
        let t=Int(date.timeIntervalSince1970)
        let key=[id,String(t),String(count(usage["inputTokens"]) ?? 0),
                 String(count(usage["outputTokens"]) ?? 0),String(count(usage["cacheTokens"]) ?? 0)].joined(separator:"#")
        let source:JSON=["type":"message","role":"assistant","timestamp":t,
                         "message":["usage":usage],"id":key]
        return buddy(source,client:"codebuddy")
    }

    static func buddy(_ row:JSON,client:String)->ProviderEvent? {
        let kind=row["type"] as? String
        guard kind=="function_call" || (kind=="message" && row["role"] as? String=="assistant"),
              row["status"]==nil || row["status"] as? String=="completed" else {return nil}
        let info=row["providerData"] as? JSON, message=row["message"] as? JSON
        let model=info?["model"] ?? info?["requestModelId"] ?? message?["model"]
        let id=info?["messageId"] ?? info?["traceId"] ?? row["id"]
        var key:String?
        if let id=id as? String,!id.isEmpty {
            key=(row["sessionId"] as? String ?? "")+"#"+id
        }
        for raw in [message?["usage"],info?["usage"],info?["rawUsage"]] {
            guard let u=raw as? JSON else {continue}
            func field(_ names:String...)->Any? {
                for name in names {if let v=u[name] {return v}}
                return nil
            }
            let input=field("cachedMissTokens","cacheMissTokens","input_tokens","inputTokens","prompt_tokens")
            let output=field("output_tokens","outputTokens","completion_tokens")
            let read=field("cache_read_input_tokens","cacheReadInputTokens","cacheTokens","prompt_cache_hit_tokens","cached_tokens")
            let write=field("cache_creation_input_tokens","cacheCreationInputTokens","cachedWriteTokens","prompt_cache_write_tokens")
            let reasoning=field("completion_thinking_tokens","completionThinkingTokens","reasoning_tokens")
            if let result=measured(client,id:key,at:row["timestamp"],model:model ?? u["model"],input:input,output:output,
                                   read:read,write:write,reasoning:reasoning,total:field("total_tokens","totalTokens"),separate:true) {
                return result
            }
        }
        return nil
    }

    static func harness(_ file:JSON,id:String) -> ProviderEvent? {
        // Fallback for missing or truncated logs. This is a whole-client
        // checkpoint, so the last selected model cannot identify all calls.
        let record=file["record"] as? JSON ?? file
        guard let rows=record["rows"] as? JSON else {return nil}
        func state(_ key:String)->JSON? {
            guard let row=rows[key] as? JSON else {return nil}
            return row["val"] as? JSON ?? row
        }
        guard let totals=state("tokenUsage")?["totals"] as? JSON else {return nil}
        let info=record["identity"] as? JSON
        guard info?["isSeeded"] as? Bool != true,(info?["seedLength"] as? Int ?? 0)==0,
              (info?["delegationDepth"] as? Int ?? 0)==0,info?["origin"] as? String != "subagent",
              info?["parentSession"]==nil || info?["parentSession"] is NSNull else {return nil}
        let at=state("sessionListMetadata")?["lastPromptAt"] ?? info?["createdAt"]
        return event("dsh",id:id,at:at,model:nil,input:totals["uncachedInputTokens"],
                     output:totals["outputTokens"],read:totals["cacheReadTokens"],
                     write:totals["cacheWriteTokens"],disjoint:true)
    }

    static func line(_ row:JSON,provider:ProviderID) -> ProviderEvent? {
        switch provider {
        case .kimi:
            // These are increments, including compaction and prediction. A
            // status update in the newer wire is not a second increment.
            func usageEvent(_ usage:JSON,_ id:Any?,_ date:Any?,_ model:Any?)->ProviderEvent? {
                let i=usage["inputOther"] ?? usage["input_other"]
                let h=usage["inputCacheRead"] ?? usage["input_cache_read"]
                let w=usage["inputCacheCreation"] ?? usage["input_cache_creation"]
                return event("kimi",id:id,at:date,model:model,input:i ?? 0,output:usage["output"] ?? 0,
                             read:h,write:w,disjoint:true)
            }
            if row["type"] as? String=="usage.record",
               let scope=row["usageScope"] as? String, ["turn","session","prediction"].contains(scope),
               let usage=row["usage"] as? JSON {
                return usageEvent(usage,row["messageId"],row["time"],row["model"])
            }
            guard let message=row["message"] as? JSON, message["type"] as? String=="StatusUpdate",
                  let payload=message["payload"] as? JSON,let usage=payload["token_usage"] as? JSON else {return nil}
            return usageEvent(usage,payload["message_id"],row["timestamp"],payload["model"])
        case .qwen:
            guard row["type"] as? String=="assistant",let usage=row["usageMetadata"] as? JSON,
                  let prompt=count(usage["promptTokenCount"]) else {return nil}
            let output:Int
            if let total=count(usage["totalTokenCount"]),total>0,total>=prompt {
                // Some model adapters already include thinking in candidates.
                output=total-prompt
            } else if let candidates=count(usage["candidatesTokenCount"]) {
                // OpenAI-compatible Qwen adapters write 0 for an absent
                // total and include reasoning in the completion count.
                let embedded=candidates>0 && count(usage["totalTokenCount"])==0
                output=candidates+(embedded ? 0:(count(usage["thoughtsTokenCount"]) ?? 0))
            } else {return nil}
            let cached=usage["cachedInputTokensReported"] as? Bool == false ? nil:usage["cachedContentTokenCount"]
            return event("qwen",id:row["uuid"],at:row["timestamp"],model:row["model"],
                         input:prompt,output:output,read:cached)
        case .grok:
            guard let params=row["params"] as? JSON, let update=params["update"] as? JSON,
                  update["sessionUpdate"] as? String=="turn_completed",
                  let usage=update["usage"] as? JSON else {return nil}
            let time=(params["_meta"] as? JSON)?["agentTimestampMs"] ?? row["timestamp"]
            return event("grok",id:update["prompt_id"] ?? update["promptId"],at:time,model:usage["primaryModelId"],
                         input:usage["inputTokens"],output:usage["outputTokens"],read:usage["cachedReadTokens"])
        case .minimax:
            guard let message=row["message"] as? JSON else {return nil}
            let id=row["message_id"] ?? message["id"] ?? row["id"]
            if message["role"] as? String=="toolResult",message["toolName"] as? String=="advisor",
               let details=message["details"] as? JSON {
                return event("minimax",id:id,at:message["timestamp"],model:details["modelId"],
                             input:details["inputTokens"],output:details["outputTokens"],read:nil)
            }
            guard message["role"] as? String=="assistant",let u=message["usage"] as? JSON else {return nil}
            let output=count(u["output"])
            let thought=count(u["reasoning"]) ?? 0
            return event("minimax",id:id,at:message["timestamp"],model:message["model"],input:u["input"],
                         output:output.map{$0+(thought>$0 ? thought:0)},read:u["cacheRead"],write:u["cacheWrite"],disjoint:true)
        case .glm:
            guard row["role"] as? String=="assistant" else {return nil}
            for key in ["usage","token_usage"] {
                guard let u=row[key] as? JSON else {continue}
                let input=u["prompt_tokens"] ?? u["input_tokens"] ?? u["inputTokens"] ?? u["input"]
                let output=u["completion_tokens"] ?? u["output_tokens"] ?? u["outputTokens"] ?? u["output"]
                let details=u["prompt_tokens_details"] as? JSON
                let read=u["cache_read"] ?? u["input_cache_read"] ?? u["cache_read_tokens"] ?? u["cacheReadTokens"]
                let write=u["cache_write"] ?? u["input_cache_creation"] ?? u["cache_write_tokens"] ?? u["cacheCreationTokens"]
                let total=u["total"] ?? u["totalTokens"] ?? u["total_tokens"]
                if let result=measured("glm",id:row["id"],at:row["timestamp"],model:row["model"],
                    input:input,output:output,read:details?["cached_tokens"] ?? read,write:write,
                    reasoning:u["reasoning"] ?? u["reasoningTokens"],total:total,separate:details==nil && u["prompt_tokens"]==nil) {
                    return result
                }
            }
            return nil
        case .openclaw:
            guard let msg=row["message"] as? JSON,msg["role"] as? String=="assistant",
                  let u=msg["usage"] as? JSON else {return nil}
            let input=u["input"] ?? u["inputTokens"] ?? u["input_tokens"] ?? u["prompt_tokens"]
            let output=u["output"] ?? u["outputTokens"] ?? u["output_tokens"] ?? u["completion_tokens"]
            let read=u["cacheRead"] ?? u["cache_read_input_tokens"] ?? u["cacheReadTokens"] ?? u["cached_tokens"]
            let write=u["cacheWrite"] ?? u["cache_creation_input_tokens"] ?? u["cacheWriteTokens"]
            let reasoning=u["reasoning"] ?? u["reasoningTokens"] ?? u["reasoning_tokens"]
            let total=u["totalTokens"] ?? u["total_tokens"] ?? u["total"]
            let id=row["id"] ?? msg["id"] ?? row["messageId"]
            let at=row["timestamp"] ?? msg["timestamp"]
            let model=msg["model"] ?? row["model"]
            return measured("openclaw",id:id,at:at,model:model,input:input,output:output,
                            read:read,write:write,reasoning:reasoning,total:total,separate:true)
        case .cursor:
            let msg=row["message"] as? JSON
            if let role=(msg?["role"] ?? row["role"]) as? String,role != "assistant" {return nil}
            guard let u=(msg?["usage"] ?? row["usage"] ?? row["tokenUsage"] ?? row["metrics"]) as? JSON else {return nil}
            let input=u["inputTokens"] ?? u["input_tokens"] ?? u["prompt_tokens"] ?? u["input"]
            let output=u["outputTokens"] ?? u["output_tokens"] ?? u["completion_tokens"] ?? u["output"]
            let read=u["cacheReadTokens"] ?? u["cache_read_input_tokens"] ?? u["cacheRead"] ?? u["cached_tokens"]
            let write=u["cacheWriteTokens"] ?? u["cache_creation_input_tokens"] ?? u["cacheWrite"]
            let reasoning=u["reasoningTokens"] ?? u["reasoning_tokens"] ?? u["reasoning"]
            let total=u["totalTokens"] ?? u["total_tokens"] ?? u["total"]
            let id=row["id"] ?? msg?["id"] ?? row["requestId"] ?? row["turnId"]
            let at=row["timestamp"] ?? msg?["timestamp"] ?? row["createdAt"]
            let model=msg?["model"] ?? row["model"] ?? u["model"]
            return measured("cursor",id:id,at:at,model:model,input:input,output:output,
                            read:read,write:write,reasoning:reasoning,total:total,separate:true)
        default:return nil
        }
    }

    static func opencodeMessage(_ row:JSON,id fallbackID:String)->ProviderEvent? {
        guard row["role"] as? String=="assistant",let tokens=row["tokens"] as? JSON else {return nil}
        let cache=tokens["cache"] as? JSON
        let time=row["time"] as? JSON
        let at=time?["completed"] ?? time?["created"] ?? row["timestamp"]
        return measured("opencode",id:row["id"] ?? fallbackID,at:at,model:row["modelID"] ?? row["model"],
                        input:tokens["input"],output:tokens["output"],
                        read:cache?["read"] ?? tokens["cacheRead"],write:cache?["write"] ?? tokens["cacheWrite"],
                        reasoning:tokens["reasoning"],total:tokens["total"],separate:true)
    }

    static func copilotLine(_ row:JSON,session:String)->[ProviderEvent] {
        let kind=(row["type"] as? String) ?? ""
        let data=row["data"] as? JSON ?? row
        let at=row["timestamp"] ?? data["timestamp"]
        if kind=="session.shutdown",let metrics=data["modelMetrics"] as? [String:JSON] {
            var out=[ProviderEvent]()
            for (model,entry) in metrics.sorted(by:{$0.key<$1.key}) {
                guard let u=entry["usage"] as? JSON else {continue}
                let key="\(session)#\(model)"
                if let e=measured("copilot-summary",id:key,at:at,model:model,
                                  input:u["inputTokens"] ?? u["input_tokens"],
                                  output:u["outputTokens"] ?? u["output_tokens"],
                                  read:u["cacheReadTokens"] ?? u["cache_read_input_tokens"],
                                  write:u["cacheWriteTokens"] ?? u["cache_creation_input_tokens"],
                                  reasoning:u["reasoningTokens"] ?? u["reasoning_tokens"],
                                  total:u["totalTokens"] ?? u["total_tokens"],separate:true) {
                    out.append(e)
                }
            }
            return out
        }
        guard let u=(data["usage"] ?? row["usage"]) as? JSON else {return []}
        let id=row["id"] ?? data["messageId"] ?? data["id"]
        let model=data["model"] ?? row["model"] ?? u["model"]
        if let e=measured("copilot",id:id,at:at,model:model,
                          input:u["inputTokens"] ?? u["input_tokens"] ?? u["prompt_tokens"],
                          output:u["outputTokens"] ?? u["output_tokens"] ?? u["completion_tokens"],
                          read:u["cacheReadTokens"] ?? u["cache_read_input_tokens"] ?? u["cached_tokens"],
                          write:u["cacheWriteTokens"] ?? u["cache_creation_input_tokens"],
                          reasoning:u["reasoningTokens"] ?? u["reasoning_tokens"],
                          total:u["totalTokens"] ?? u["total_tokens"],separate:true) {
            return [e]
        }
        return []
    }
}

enum LocalUsageSQLite {
    // The regular ledger never selects paths. Scratch analysis adds only
    // explicit workspace fields and request timestamps, never chat bodies.
    static func read(_ file:URL,provider:ProviderID,capture:LocalFactCapture?,cancelled:()->Bool) -> [ProviderEvent]? {
        var handle:OpaquePointer?
        let flags=SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_NOFOLLOW
        guard sqlite3_open_v2(file.path,&handle,flags,nil)==SQLITE_OK, let db=handle else {
            sqlite3_close(handle);return nil
        }
        defer {sqlite3_close(db)}
        sqlite3_busy_timeout(db,75)
        sqlite3_exec(db,"PRAGMA trusted_schema=OFF",nil,nil,nil)
        func has(_ table:String,_ column:String)->Bool {
            sqlite3_table_column_metadata(db,"main",table,column,nil,nil,nil,nil,nil)==SQLITE_OK
        }
        func query(_ sql:String,modern:Bool=false) -> [ProviderEvent]? {
            var raw:OpaquePointer?
            guard sqlite3_prepare_v2(db,sql,-1,&raw,nil)==SQLITE_OK, let stmt=raw else {return nil}
            defer {sqlite3_finalize(stmt)}
            func text(_ column:Int32) -> String? {
                guard sqlite3_column_bytes(stmt,column)<=256 else {return nil}
                return sqlite3_column_text(stmt,column).map{String(cString:$0)}
            }
            func number(_ column:Int32) -> Int? {
                sqlite3_column_type(stmt,column)==SQLITE_INTEGER ? Int(sqlite3_column_int64(stmt,column)):nil
            }
            func timestamp(_ column:Int32) -> Any? {
                switch sqlite3_column_type(stmt,column) {
                case SQLITE_INTEGER:return Int(sqlite3_column_int64(stmt,column))
                case SQLITE_FLOAT:return sqlite3_column_double(stmt,column)
                case SQLITE_TEXT:return text(column)
                default:return nil
                }
            }
            func directory(_ column:Int32)->String? {
                guard sqlite3_column_type(stmt,column)==SQLITE_TEXT,sqlite3_column_bytes(stmt,column)<=4096,
                      let bytes=sqlite3_column_text(stmt,column) else {return nil}
                let raw=String(bytes:UnsafeBufferPointer(start:bytes,count:Int(sqlite3_column_bytes(stmt,column))),encoding:.utf8)
                // Some clients store a URI object. Validate the scheme and
                // authority before extracting any apparent local path.
                guard let raw,raw.first=="{",let object=dict(Data(raw.utf8)) else {return raw}
                var location=ProjectLocation()
                location.update(["workspace":object])
                return location.path ?? ""
            }
            var events=[ProviderEvent]()
            while !cancelled() {
                switch sqlite3_step(stmt) {
                case SQLITE_DONE:return events
                case SQLITE_ROW:
                    if provider == .tencent || provider == .workbuddy {
                        // WorkBuddy's legacy database stores session totals
                        // only. Splitting them into prompt/output invents data.
                        guard let session=text(0),!session.isEmpty,let stamp=number(1),let date=unix(stamp),
                              let total=number(2) else {continue}
                        let hash=Data(SHA256.hash(data:Data(session.utf8)).prefix(16)).base64EncodedString()
                        let event=ProviderEvent(id:"local:workbuddy:"+hash,date:date,total:total)
                        if event.usable {events.append(event)}
                    } else if provider == .hermes {
                        // Hermes normalizes input_tokens to fresh input (excluding cache).
                        // output_tokens already includes reasoning_tokens.
                        if let event=LocalUsageIndex.event("hermes",id:text(0),at:timestamp(1),model:text(2),
                            input:number(3),output:number(4),read:number(5),write:number(6),disjoint:true) {
                            events.append(event)
                            capture?.record(event,path:nil,start:nil,end:nil,write:number(6))
                        }
                    } else if provider == .opencode {
                        if let event=LocalUsageIndex.measured("opencode",id:text(0),at:timestamp(1),model:text(2),
                            input:number(3),output:number(4),read:number(5),write:number(6),reasoning:number(7),
                            total:number(8),separate:true) {
                            events.append(event)
                            capture?.record(event,path:directory(9),start:unix(timestamp(10)),end:unix(timestamp(11)),
                                            write:number(6),root:directory(12))
                        }
                    } else if modern {
                        if let event=LocalUsageIndex.measured("glm",id:text(0),at:number(1),model:text(2),
                            input:number(3),output:number(4),read:number(5),write:number(6),reasoning:number(7),
                            total:number(8),separate:true) {
                            events.append(event)
                            capture?.record(event,path:nil,start:nil,end:nil,write:number(6))
                        }
                    } else if let event=LocalUsageIndex.event(provider.rawValue,id:text(0),at:number(1),model:text(2),
                            input:number(3),output:number(4),read:number(5),write:number(6),disjoint:provider == .minimax) {
                        events.append(event)
                        if provider == .cursor {
                            capture?.record(event,path:directory(7),start:unix(timestamp(8)),end:unix(timestamp(9)),
                                            write:number(6),root:directory(10))
                        } else {capture?.record(event,path:nil,start:nil,end:nil,write:number(6))}
                    }
                default:return nil
                }
            }
            return nil
        }
        if provider == .hermes {
            if let rows=query("""
                SELECT session_id || ':' || COALESCE(model,'') || ':' || COALESCE(task,''),
                       COALESCE(last_seen, first_seen), model,
                       COALESCE(input_tokens,0), COALESCE(output_tokens,0),
                       cache_read_tokens, cache_write_tokens
                  FROM session_model_usage
                 WHERE COALESCE(input_tokens,0)+COALESCE(output_tokens,0)+COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0) > 0
                """),!rows.isEmpty {return rows}
            return query("""
                SELECT id, COALESCE(ended_at, started_at), model,
                       COALESCE(input_tokens,0), COALESCE(output_tokens,0),
                       cache_read_tokens, cache_write_tokens
                  FROM sessions
                 WHERE COALESCE(input_tokens,0)+COALESCE(output_tokens,0)+COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0) > 0
                """)
        }
        if provider == .opencode {
            var extra=""
            if capture != nil {
                let linked=has("session","id") && has("message","session_id")
                let session=linked && has("session","directory")
                    ? "(SELECT directory FROM session WHERE session.id=message.session_id)" : "NULL"
                let project=linked && has("session","project_id") && has("project","id") && has("project","worktree")
                    ? "(SELECT p.worktree FROM session s JOIN project p ON p.id=s.project_id WHERE s.id=message.session_id)" : "NULL"
                let workspace="""
                    COALESCE(json_extract(data,'$.workspacePath'),json_extract(data,'$.workspace_path'),
                             json_extract(data,'$.workspaceRoot'),json_extract(data,'$.workspace_root'),
                             json_extract(data,'$.projectPath'),json_extract(data,'$.project_path'),
                             json_extract(data,'$.workspace'))
                    """
                extra="""
                    , COALESCE(json_extract(data,'$.path.cwd'),json_extract(data,'$.cwd'),
                               json_extract(data,'$.working_directory'),json_extract(data,'$.workingDirectory'),\(workspace),\(session)),
                      COALESCE(json_extract(data,'$.time.created'),time_created),json_extract(data,'$.time.completed'),
                      COALESCE(NULLIF(json_extract(data,'$.path.root'),'/'),json_extract(data,'$.git.root'),
                               json_extract(data,'$.projectRoot'),NULLIF(\(project),'/'),\(workspace))
                    """
            }
            return query("""
                SELECT id,
                       COALESCE(json_extract(data,'$.time.completed'), time_updated, time_created),
                       json_extract(data,'$.modelID'),
                       json_extract(data,'$.tokens.input'),
                       json_extract(data,'$.tokens.output'),
                       json_extract(data,'$.tokens.cache.read'),
                       json_extract(data,'$.tokens.cache.write'),
                       json_extract(data,'$.tokens.reasoning'),
                       json_extract(data,'$.tokens.total') \(extra)
                  FROM message
                 WHERE json_valid(data) AND json_extract(data,'$.role')='assistant'
                   AND json_type(data,'$.tokens')='object'
                """)
        }
        if provider == .cursor {
            // Optional read-only usage rows from Cursor chat store.db; never touches state.vscdb auth.
            var extra=""
            if capture != nil {
                func columns(_ fields:[String])->String {
                    let paths=fields.filter{has("messages",$0)}
                    return paths.isEmpty ? "NULL":"COALESCE("+paths.joined(separator:",")+",NULL)"
                }
                let path=columns(["cwd","working_directory","workingDirectory","directory"])
                let root=columns(["repo_root","project_root","workspace_root","workspace_path","workspacePath",
                                  "workspace_uri","project_path","workspace"])
                let start=has("messages","started_at") ? "started_at":"NULL"
                let end=has("messages","completed_at") ? "completed_at":"NULL"
                extra=", \(path), \(start), \(end), \(root)"
            }
            return query("""
                SELECT id, COALESCE(updated_at, created_at), model,
                       input_tokens, output_tokens, cache_read_tokens, cache_write_tokens \(extra)
                  FROM messages
                 WHERE COALESCE(input_tokens,0)+COALESCE(output_tokens,0) > 0
                """) ?? []
        }
        if provider == .tencent || provider == .workbuddy {
            return query("SELECT session_id, updated_at, used FROM session_usage WHERE used>0")
        }
        if provider == .glm {
            if let rows=query("""
                SELECT id, COALESCE(completed_at, started_at), model_id,
                       input_tokens, output_tokens, cache_read_input_tokens,
                       cache_creation_input_tokens, reasoning_tokens, computed_total_tokens
                  FROM model_usage
                """,modern:true) {return rows}
            return query("""
                SELECT id, COALESCE(completed_at, started_at), model_id,
                       input_tokens, output_tokens, cache_read_input_tokens, NULL
                  FROM model_usage
                """)
        }
        let tokens=query("""
            SELECT CAST(id AS TEXT) || ':' || ts, ts, model,
                   input_tokens, output_tokens, cache_read_tokens, cache_write_tokens
              FROM local_runtime_token_usage
            """)
        if let tokens,!tokens.isEmpty {return tokens}
        // Some V2 clients keep usage only in their message store.
        return query("""
            SELECT msg_id, created_at_ms, json_extract(data_json,'$.context_usage_telemetry.model'),
                   json_extract(data_json,'$.usage.input_tokens'), json_extract(data_json,'$.usage.output_tokens'),
                   json_extract(data_json,'$.usage.cache_read'), json_extract(data_json,'$.usage.cache_write')
              FROM local_runtime_message_rows
             WHERE json_valid(data_json) AND json_type(data_json,'$.usage')='object'
            """) ?? tokens
    }
}
