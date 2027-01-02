import Foundation
import CoreFoundation

enum TaskPortTests {
    static func run() {
        let name="local.clearlove.AgentIsland.task.test."+UUID().uuidString
        let server=TaskPort(name:name)
        defer {server.stop()}
        var updates=[ProviderTurn]()
        server.event={ event in
            precondition(Thread.isMainThread)
            guard event.provider != .baidu else {return false}
            updates.append(event)
            return true
        }
        let now=Date()
        func send(_ line:String,_ offset:Double=0)->Bool {
            server.receive(Data(line.utf8),now:now.addingTimeInterval(offset))
        }
        precondition(send("deepseek\tdeploy-1.0_test\trunning"))
        precondition(send("deepseek\tdeploy-1.0_test\tpermission\tconfirm_2",1))
        precondition(updates.last?.state == .permission && updates.last?.requestID=="confirm_2")
        precondition(send("deepseek\tdeploy-1.0_test\trunning",2))
        precondition(send("deepseek\tdeploy-1.0_test\tquestion",3))
        precondition(send("deepseek\tdeploy-1.0_test\tdone\t475",4))
        precondition(updates.last?.start==now && updates.last?.tokens==475 && updates.last?.requestID==nil)
        precondition(send("kimi\tx\tfailed") && send("qwen\tx\tcancelled") && send("glm\tx\tdone\t0"))
        precondition(updates.last?.start==nil && updates.last?.tokens==0)
        let key=UUID().uuidString.lowercased(), requestID=UUID().uuidString
        let prefix="kimi\t"+key+"\t"
        var tabs=[ProviderTurn]()
        func fromBrowser(_ row:String,_ offset:Double=0)->Bool {
            server.receive(Data(row.utf8),now:now.addingTimeInterval(offset),operation:2)
        }
        precondition(!fromBrowser(prefix+"running"))
        server.browser={ turn in
            precondition(Thread.isMainThread)
            guard turn.provider != .baidu else {return false}
            tabs.append(turn)
            return true
        }
        let cliCount=updates.count
        precondition(send(prefix+"running"))
        precondition(fromBrowser(prefix+"running",1))
        precondition(fromBrowser(prefix+"permission\t"+requestID,2))
        precondition(tabs.last?.requestID==requestID && tabs.last?.state == .permission)
        precondition(fromBrowser(prefix+"running",3))
        precondition(fromBrowser(prefix+"done\t48",4))
        precondition(tabs.last?.start==now.addingTimeInterval(1) && tabs.last?.tokens==48 && tabs.last?.id==key)
        precondition(fromBrowser(prefix+"running",5))
        precondition(fromBrowser(prefix+"cleared",6))
        precondition(tabs.last?.state == .cleared && tabs.last?.start==now.addingTimeInterval(5))
        precondition(fromBrowser(prefix+"question",7) && tabs.last?.start==nil)
        precondition(send(prefix+"done\t50",8))
        precondition(updates.count==cliCount+2 && updates.last?.start==now && updates.last?.tokens==50)
        precondition(!send(prefix+"cleared"))
        for line in ["kimi\tid\trunning","kimi\t"+String(repeating:"0",count:36)+"\tdone",
                     "baidu\t"+key+"\trunning",prefix+"permission\tuser-text",prefix+"done\t"+requestID,
                     prefix+"question\t"+requestID+"\tmore",prefix+"running\t-1"] {
            precondition(!fromBrowser(line))
        }
        precondition(!server.receive(Data((prefix+"running").utf8),now:now,operation:3))
        precondition(tabs.count==7)
        print("PASS browser UUID validation, separate start times, interaction and cleared state")
        let count=updates.count
        for line in ["","kimi","grok\tx","grok\t\trunning","xx\tt\tdone","kimi\tid\tcleared",
                     "kimi\t$cmd\trunning","grok\t../a\tdone","kimi\tx\tdone\t-1","kimi\tx\tdone\t1.4",
                     "kimi\tx\tdone\t1000000000001","qwen\tx\tquestion\tmy prompt","glm\t测试\tdone",
                     "kimi\tx\tpermission\t", "doubao\tx\tpermission\t1\t2","tencent\tx\tdone\tfalse",
                     "grok\tsk-test-fixture\trunning","deepseek\tx\tpermission\tsk-test-fixture",
                     "baidu\tx\trunning","deepseek\tx\trunning\n", "kimi\tx\trunning\t1\t",
                     "kimi\t"+String(repeating:"x",count:97)+"\tdone",String(repeating:"x",count:257)] {
            precondition(!send(line))
        }
        precondition(updates.count==count)
        print("PASS task hook allowlist, opaque IDs, counters, resumption, disabled provider and malformed input")
        precondition(!send("deepReady") && !fromBrowser("deepReady"))
        precondition(!server.receive(Data("deepReady".utf8),now:now,operation:3))
        precondition(updates.count==count && tabs.count==7)
        server.stop()
        print("PASS retired platform hint cannot trigger task events")

        // Phase 3: interactive CLI hook approval & question reply protocol (ops 4/5/6)
        do {
            let interactivePort=TaskPort(name:"local.clearlove.AgentIsland.task.test.i."+UUID().uuidString)
            var prompts=[InteractivePrompt](),cancelledIDs=[String]()
            interactivePort.interactivePrompt={ prompts.append($0); return true }
            interactivePort.interactiveCancelled={ cancelledIDs.append($0) }
            let pid1=UUID().uuidString.lowercased(),pid2=UUID().uuidString.lowercased()
            let permPayload=try! JSONSerialization.data(withJSONObject:[
                "id":pid1,"source":"claude","kind":"permission","title":"Run npm test"
            ])
            precondition(interactivePort.handleMessage(permPayload,now:now,operation:4)==Data([1]))
            precondition(prompts.count==1 && prompts[0].card == .native(.claude) && prompts[0].kind == .permission)
            precondition(prompts[0].isPending(at:now.addingTimeInterval(180)) &&
                         !prompts[0].isPending(at:now.addingTimeInterval(181)) &&
                         !prompts[0].isPending(at:now.addingTimeInterval(-1)))
            interactivePort.resolveInteractive(pid1,decision:.reply("OK"),now:now)
            let pendingRaw=interactivePort.handleMessage(Data(pid1.utf8),now:now,operation:5)
            precondition((dict(pendingRaw)?["status"] as? String)=="pending")
            interactivePort.resolveInteractive(pid1,decision:.allow,now:now)
            precondition(!interactivePort.receiveInteractive(permPayload,now:now))
            let resolvedRaw=interactivePort.handleMessage(Data(pid1.utf8),now:now,operation:5)
            precondition((dict(resolvedRaw)?["status"] as? String)=="resolved" && (dict(resolvedRaw)?["decision"] as? String)=="allow")
            let qPayload=try! JSONSerialization.data(withJSONObject:[
                "id":pid2,"source":"hermes","kind":"question","title":"Choose target","options":["Prod","Staging"]
            ])
            precondition(interactivePort.handleMessage(qPayload,now:now,operation:4)==Data([1]))
            for wrong in [InteractivePrompt.Decision.allow,.deny,.reply("   ")] {
                interactivePort.resolveInteractive(pid2,decision:wrong,now:now)
                let poll=interactivePort.pollInteractive(Data(pid2.utf8),now:now)
                precondition(dict(poll)?["status"] as? String=="pending")
            }
            precondition(prompts.allSatisfy{$0.accepts(.open) && $0.accepts(.cancelled)})
            print("PASS wrong CLI decisions leave both request kinds pending for an explicit valid response")
            interactivePort.resolveInteractive(pid2,decision:.reply("Staging"),now:now)
            let qResolved=interactivePort.handleMessage(Data(pid2.utf8),now:now,operation:5)
            precondition((dict(qResolved)?["decision"] as? String)=="reply" && (dict(qResolved)?["answer"] as? String)=="Staging")
            let secretPayload=try! JSONSerialization.data(withJSONObject:[
                "id":UUID().uuidString.lowercased(),"source":"claude","kind":"permission","title":"Use sk-secret-123"
            ])
            precondition(interactivePort.handleMessage(secretPayload,now:now,operation:4)==Data([0]))
            let pid3=UUID().uuidString.lowercased()
            let cancelPayload=try! JSONSerialization.data(withJSONObject:[
                "id":pid3,"source":"codex","kind":"permission","title":"Write file"
            ])
            precondition(interactivePort.handleMessage(cancelPayload,now:now,operation:4)==Data([1]))
            precondition(interactivePort.handleMessage(Data(pid3.utf8),now:now,operation:6)==Data([1]))
            precondition(cancelledIDs==[pid3])
            precondition(interactivePort.receiveInteractive(cancelPayload,now:now))
            precondition(!interactivePort.receiveInteractive(cancelPayload,now:now))
            let expired=now.addingTimeInterval(181)
            interactivePort.resolveInteractive(pid3,decision:.allow,now:expired)
            let late=interactivePort.pollInteractive(Data(pid3.utf8),now:expired)
            precondition(dict(late)?["status"] as? String=="unknown")
            interactivePort.pruneInteractive(now:expired)
            precondition(cancelledIDs==[pid3,pid3])
            print("PASS an expired CLI request cannot resolve and emits one cancellation")
            print("PASS duplicate CLI IDs cannot supersede a live request and expiry prunes its inbox entry")
            print("PASS interactive CLI hook permission/question registration, resolution, secret filtering and cancellation")
        }

        guard CommandLine.arguments.contains("--turn-watch") else {return}
        server.start()
        let done=DispatchSemaphore(value:0)
        DispatchQueue.global(qos:.utility).async {
            guard let remote=CFMessagePortCreateRemote(nil,name as CFString) else {preconditionFailure("Missing test task port")}
            func request(_ id:Int32,_ body:String,_ expected:UInt8) {
                var response:Unmanaged<CFData>?
                let result=CFMessagePortSendRequest(remote,id,Data(body.utf8) as CFData,1,2,CFRunLoopMode.defaultMode.rawValue,&response)
                precondition(result==kCFMessagePortSuccess && (response!.takeRetainedValue() as Data)==Data([expected]))
            }
            request(1,"minimax\tjob\trunning",1)
            request(1,"minimax\tjob\tdone\t52",1)
            request(1,"baidu\tjob\trunning",0)
            request(1,"minimax\tjob\tdone\t0\textra",0)
            request(2,"minimax\tjob\trunning",0)
            request(2,prefix+"running",1)
            request(2,prefix+"cleared",1)
            request(3,prefix+"running",0)
            request(3,"deepReady",0)
            done.signal()
        }
        let deadline=Date().addingTimeInterval(6)
        while done.wait(timeout:.now()) != .success {
            precondition(Date()<deadline,"Task port did not reply")
            RunLoop.main.run(until:Date().addingTimeInterval(0.02))
        }
        precondition(updates.count==count+2 && updates.last?.tokens==52)
        precondition(tabs.count==9 && tabs.last?.state == .cleared)
        print("PASS isolated CFMessagePort main-queue delivery and positive/negative acknowledgements")
        #if ORBIT_TASK_TEST
        // Only a test-compiled CLI accepts this temporary name. It cannot
        // contact the user's actual application in this test configuration.
        func checkCLI(_ args:[String],_ expected:Int32) {
            let proc=Process()
            proc.executableURL=URL(fileURLWithPath:fm.currentDirectoryPath+"/build/orbit-task-test")
            proc.arguments=args
            proc.environment=["ORBIT_TASK_TEST_PORT":name]
            proc.standardError=FileHandle.nullDevice
            try! proc.run()
            let until=Date().addingTimeInterval(6)
            while proc.isRunning && Date()<until {RunLoop.main.run(until:Date().addingTimeInterval(0.02))}
            precondition(!proc.isRunning && proc.terminationStatus==expected)
        }
        checkCLI(["doubao","job","running"],0)
        checkCLI(["doubao","job","question","ask-1"],0)
        checkCLI(["doubao","job","done","96"],0)
        precondition(updates.last?.tokens==96)
        checkCLI(["baidu","job","running"],77)
        checkCLI(["doubao","job","done","text"],64)
        server.stop()
        checkCLI(["doubao","job","running"],69)
        print("PASS compiled hook executable, disabled provider, input errors and stopped application")
        #endif
    }
}
