import Foundation
import SQLite3

func localFactsTests(_ check:(Bool,String)->Void) {
    let root=URL(fileURLWithPath:fm.currentDirectoryPath)
        .appendingPathComponent("build/local-facts-"+UUID().uuidString)
    defer {try? fm.removeItem(at:root)}
    func file(_ path:String)->URL {
        let url=root.appendingPathComponent(path)
        try! fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        return url
    }
    func save(_ path:String,_ text:String) {try! Data(text.utf8).write(to:file(path))}
    func database(_ path:String,_ sql:String) {
        var db:OpaquePointer?
        precondition(sqlite3_open(file(path).path,&db)==SQLITE_OK)
        defer {sqlite3_close(db)}
        precondition(sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK)
    }

    let archive=file("saved.plist")
    let index=LocalUsageIndex(root:root,archive:archive)
    save(".grok/sessions/project/g/usage.json",
         #"{"turns":[{"startedAt":1770000000000,"endedAt":1770000003000,"inputTokens":80,"cachedReadTokens":60,"outputTokens":12,"primaryModelId":"demo"}]}"#)
    let grok=index.facts([.grok],cancelled:{false})
    check(grok.count==1 && grok[0].interval?.duration==3 && grok[0].model=="demo" &&
          grok[0].cache?.rate==75 && grok[0].path==nil,
          "Other local logs retain explicit request intervals and cache samples without guessing paths")
    save(".copilot/session-state/unit/events.jsonl",[
        #"{"type":"session.start","data":{"context":{"cwd":"/code/Atlas/app","gitRoot":"/code/Atlas"}}}"#,
        #"{"type":"assistant.message","id":"cp","timestamp":1770000005000,"data":{"usage":{"inputTokens":10,"outputTokens":2}}}"#,
        #"{"type":"session.start","data":{"description":"cwd /private/example"}}"#,
        #"{"type":"assistant.message","id":"cp2","timestamp":1770000006000,"data":{"usage":{"inputTokens":2,"outputTokens":1}}}"#
    ].joined(separator:"\n"))
    let copilot=index.facts([.copilot],cancelled:{false})
    check(copilot.map(\.tokens)==index.read(.copilot).map(\.total) &&
          UsageFact.projects(copilot).map(\.path)==["/code/Atlas",nil],
          "Copilot reads an explicit session context, resets at the next header and ignores free text")
    let message=#"{"role":"assistant","modelID":"demo","path":{"cwd":"/code/./one"},"tokens":{"input":40,"output":10,"cache":{"read":30,"write":20}},"time":{"created":1770000000000,"completed":1770000005000}}"#
    save(".local/share/opencode/storage/message/one/legacy.json",message)
    let legacy=index.facts([.opencode],cancelled:{false})
    check(legacy.count==1 && legacy.first?.path=="/code/one" && legacy.first?.interval?.duration==5 &&
          legacy.first?.tokens==100 && legacy.first?.input==90 && legacy.first?.output==10 &&
          legacy.first?.cache==CacheSample(hit:30,miss:60) && legacy.first?.cacheWrite==20,
          "OpenCode JSON preserves measured workspace, interval and inclusive cache buckets")

    let db=".local/share/opencode/opencode.db"
    database(db,"""
        CREATE TABLE message(id TEXT PRIMARY KEY,session_id TEXT,time_created INTEGER,time_updated INTEGER,data TEXT);
        CREATE TABLE session(id TEXT PRIMARY KEY,directory TEXT);
        INSERT INTO session VALUES('s','/code/two');
        INSERT INTO message VALUES('one','s',1770000000000,1770000005000,'\(message)');
        INSERT INTO message VALUES('two','s',1770000006000,1770000007000,'{"role":"assistant","tokens":{"input":20,"output":12}}');
        INSERT INTO message VALUES('three','missing',1770000008000,1770000009000,'{"role":"assistant","tokens":{"input":5,"output":4}}');
        """)
    let opencode=index.facts([.opencode],cancelled:{false})
    check(opencode.map(\.tokens)==index.read(.opencode).map(\.total) &&
          opencode.map(\.path)==["/code/one","/code/two",nil] && opencode.last?.interval==nil &&
          opencode.last?.cache==nil && opencode.first?.model=="demo",
          "OpenCode DB uses explicit message or session path, skips JSON duplicates and keeps missing readings unknown")

    let cursor=".cursor/projects/code-two/agent-transcripts/"
    let assistant=#"{"id":"a","role":"assistant","timestamp":1770000005000,"usage":{"inputTokens":4,"outputTokens":3,"cacheReadTokens":3,"totalTokens":7}}"#
    save(cursor+"a.jsonl",[
        #"{"type":"session","workspace":{"path":"file:///code/two"}}"#,
        #"{"role":"user","timestamp":1770000001000}"#,assistant,assistant
    ].joined(separator:"\n"))
    let fork=assistant.replacingOccurrences(of:"\"a\"",with:"\"b\"")
    save(cursor+"b.jsonl",#"{"type":"session","cwd":"/code/one"}"#+"\n"+fork)
    save(cursor+"c.jsonl",#"{"type":"session","cwd":"/code/two"}"#+"\n"+fork)
    save(cursor+"d.jsonl",[
        #"{"type":"session","cwd":"/code/other"}"#,
        #"{"role":"user","workspace":"ssh://host/project","timestamp":1770000006000}"#,
        assistant.replacingOccurrences(of:"\"a\"",with:"\"d\"")
    ].joined(separator:"\n"))
    database(".cursor/chats/group/session/store.db","""
        CREATE TABLE messages(id,updated_at,created_at,model,input_tokens,output_tokens,cache_read_tokens,cache_write_tokens,workspace_path);
        INSERT INTO messages VALUES('db',1770000009000,1770000007000,'demo',15,5,10,1,'/code/three');
        """)
    let rows=index.facts([.cursor],cancelled:{false})
    check(rows.count==4 && rows.map(\.tokens)==index.read(.cursor).map(\.total) &&
          rows.first(where:{$0.path=="/code/two"})?.interval?.duration==4 &&
          rows.last?.path=="/code/three" && rows.last?.interval==nil && rows.last?.cacheWrite==1 &&
          rows.filter{$0.path==nil && $0.interval==nil}.count==2,
          "Cursor joins explicit workspace metadata, rejects ambiguous forks and never decodes folder names")
    database(db,"""
        ALTER TABLE session ADD COLUMN project_id TEXT;
        CREATE TABLE project(id TEXT PRIMARY KEY,worktree TEXT);
        INSERT INTO project VALUES('p','/code/Atlas');
        INSERT INTO session VALUES('sub','/code/Atlas/api','p');
        INSERT INTO message VALUES('four','sub',1770000010000,1770000011000,'{"role":"assistant","tokens":{"input":10,"output":8}}');
        INSERT INTO message VALUES('five','missing',1770000012000,1770000013000,'{"role":"assistant","workspace":{"uri":"file:///code/Atlas"},"tokens":{"input":10,"output":4}}');
        INSERT INTO message VALUES('six','sub',1770000014000,1770000015000,'{"role":"assistant","workspace":{"scheme":"ssh","path":"/code/Atlas"},"tokens":{"input":4,"output":1}}');
        """)
    save(cursor+"nested.jsonl",[
        #"{"type":"session","metadata":{"workspaceFolders":[{"uri":"file:///code/Atlas/ui"}]}}"#,
        #"{"role":"user","working_directory":"/code/Atlas/api/src","timestamp":1770000001000}"#,
        assistant.replacingOccurrences(of:"\"a\"",with:"\"nested\"")
    ].joined(separator:"\n"))
    let combined=index.facts([.opencode,.cursor],cancelled:{false})
    let atlas=ProjectRow.group(UsageFact.projects(combined)).first{$0.path=="/code/Atlas"}
    check(combined.contains{$0.projectRoot=="/code/Atlas" && $0.path=="/code/Atlas/api"} &&
          combined.contains{$0.tokens==5 && $0.path==nil} &&
          atlas?.tokens==39 && atlas?.agents.count==2,
          "OpenCode project worktree and URI fields join Cursor working_directory across child directories")
    var probes=0
    let cancelled=index.facts([.opencode,.cursor]) {probes+=1;return probes>=5}
    check(cancelled.isEmpty && probes>=5,"Cancellation drops partial project facts")
    try! fm.removeItem(at:file(db))
    _=index.read(.opencode)
    let before=try! Data(contentsOf:archive)
    let fresh=index.facts([.opencode],cancelled:{false})
    check(fresh.map(\.tokens)==[100] && before == (try! Data(contentsOf:archive)) &&
          !String(decoding:before,as:UTF8.self).contains("/code/"),
          "Scratch analysis neither imports nor mutates archived provider records or persists workspace paths")
}
