import Foundation

// No NSWorkspace, AX calls, clients, or user data in this fixture.
enum ProviderWindowTests {
    static func run() {
        typealias Control=ProviderWindowControl
        typealias Target=ProviderWindowTarget
        func match(_ provider:ProviderID,_ name:String,_ package:String?=nil,_ mode:ProviderMode = .plan)->Target? {
            Target.match(name,"com.example.synthetic",package ?? name,modes:[provider:mode])
        }
        let desktop:[(ProviderID,String,String)]=[
            (.doubao,"豆包","Doubao"),(.glm,"智谱清言","智谱清言"),(.tencent,"腾讯混元","Hunyuan"),
            (.baidu,"百度千帆","Qianfan"),(.grok,"Grok","Grok"),(.qwen,"千问","Qwen"),
            (.kimi,"Kimi 智能助手","Kimi"),(.minimax,"MiniMax Agent","MiniMax"),(.deepseek,"DeepSeek","DeepSeek")
        ]
        for (provider,name,package) in desktop {
            let client=match(provider,name,package,.web)
            precondition(client?.scope == .all && client?.provider == provider)
            precondition(Target.match(name,"com.example.test",package,modes:[:])==nil)
            precondition(match(provider,name+" Helper",package)==nil && match(provider,name,"Terminal")==nil)
        }
        for bundle in ["com.google.Chrome.app.example","com.apple.Safari","com.apple.Terminal","org.mozilla.firefox",""] {
            precondition(Target.match("豆包",bundle,"豆包",modes:[.doubao:.web])==nil)
        }
        let all=ProviderWindowSample(running:true,request:.question,terminal:.done)
        for (provider,app) in [(ProviderID.grok,"Grok Build"),(.glm,"ZCode")] {
            let onlyPrompt=match(provider,app)!.filter(all)
            precondition(!onlyPrompt.running && onlyPrompt.request == .question && onlyPrompt.terminal==nil)
        }
        precondition(match(.kimi,"Kimi Code")==nil && match(.qwen,"Qwen Code")==nil &&
                     match(.deepseek,"DeepSeek Harness",nil,.local)==nil && match(.deepseek,"DeepSeek Harness")==nil)
        for mode in [ProviderMode.plan,.local,.web] {
            let work=Target.match("Kimi","com.moonshot.kimichat","Kimi",modes:[.kimi:mode])!.filter(all)
            precondition(!work.running && work.request == .question && work.terminal==nil)
            precondition(match(.kimi,"Kimi Code",nil,mode)==nil && match(.qwen,"Qwen Code",nil,mode)==nil)
            precondition(match(.minimax,"MiniMax Code",nil,mode)?.scope == .permission)
            precondition(match(.grok,"Grok Build",nil,mode)?.scope == .prompts && match(.glm,"ZCode",nil,mode)?.scope == .prompts)
        }
        let mini=match(.minimax,"MiniMax Code")!
        precondition(mini.filter(all).request==nil && mini.filter(.init(request:.permission)).request == .permission)
        for s in ["错误","error","Stop","停止","请授权这个网站","The task completed","403","重试","确认","OK"] {
            precondition(Control.button(s)==nil && Control.status(s)==nil)
        }
        precondition(Control.button("停止生成") == .generating && Control.button("Stop generating") == .generating)
        precondition(Control.status("回答完成。") == .done && Control.status("Generation failed.") == .failed)
        precondition(Control.status("已停止回答") == .cancelled && Control.status("I saw task failed") == nil)
        precondition(Control.heading("需要你回答") == .question && Control.heading("Question for you") == .question)
        precondition(Control.total("本轮总消耗 1,232 tokens")==1232 && Control.total("This turn total tokens: 429")==429)
        for label in ["2,521 tokens","本月总计 22 tokens","This turn total tokens: 1.2K","This conversation total tokens: 372","本次总计 1,2 tokens"] {
            precondition(Control.total(label)==nil)
        }
        var sample=ProviderWindowSample()
        sample.add([.allow]);sample.add([.deny])
        precondition(sample.request==nil)
        for group:Set<Control> in [[.send,.input],[.input,.submit],[.answer,.cancel],[.skip,.question],
                                   [.deny],[.once],[.cancel,.allow],[.cancel,.submit],[.input,.send,.question]] {
            precondition(Control.request(group)==nil)
        }
        for group:Set<Control> in [[.allow,.deny],[.once,.cancel],[.permission,.allow,.cancel]] {
            precondition(Control.request(group) == .permission)
        }
        for group:Set<Control> in [[.answer,.skipQuestion],[.submit,.question,.input],[.answer,.question,.skip]] {
            precondition(Control.request(group) == .question)
        }
        let now=Date()
        var tracker=ProviderWindowProgress(.doubao)
        func read(_ signal:ProviderWindowSample,_ offset:Double)->ProviderTurn? {
            tracker.update(signal,at:now.addingTimeInterval(offset))
        }
        precondition(read(.init(terminal:.done),0)==nil)
        let active=read(.init(running:true,terminal:.done),1)!
        precondition(active.state == .running && active.provider == .doubao)
        precondition(read(.init(ready:true,terminal:.done),2)==nil) // stale live region
        let first=read(.init(request:.permission),3)!
        precondition(first.state == .permission && first.id==active.id && first.requestID != nil)
        precondition(read(.init(request:.permission),4)==nil)
        let other=read(.init(request:.question),5)!
        precondition(other.state == .question && first.id==other.id && first.requestID != other.requestID)
        precondition(read(.init(running:true),6)?.state == .running)
        let done=read(.init(terminal:.done,tokens:871),7)!
        precondition(done.tokens==871)
        precondition(done.state == .done && done.id==active.id && done.start==active.start && done.requestID==nil)
        precondition(read(.init(terminal:.done),8)==nil && tracker.turn==nil)
        let second=read(.init(running:true,tokens:871),9)!
        let error=read(.init(terminal:.failed,tokens:871),10)!
        precondition(second.id != active.id && error.state == .failed && error.tokens==nil)
        precondition(read(.init(running:true),11)?.state == .running && read(.init(terminal:.cancelled),12)?.state == .cancelled)
        precondition(read(.init(request:.question),13)?.state == .question)
        precondition(read(.init(terminal:.done),14)==nil && read(.init(ready:true),16)?.state == .cleared)
        precondition(read(.init(running:true),17)?.state == .running)
        precondition(read(.init(ready:true),18)==nil && read(.init(ready:true),20)?.state == .cleared)
        precondition(read(.init(request:.permission),21)?.state == .permission)
        precondition(read(.init(complete:false),22)==nil && read(.init(complete:false),24)==nil)
        precondition(tracker.clear(at:now)?.state == .cleared && tracker.clear(at:now)==nil)
        print("PASS provider desktop allowlist, isolated prompt controls, source ownership, pause/resume, explicit ends and silent clears")
    }
}
