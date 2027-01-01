import Foundation

enum ProviderJournalTests {
    static func run() {
        let now=Date(),store=ProviderJournal()
        let modes=Dictionary(uniqueKeysWithValues:ProviderID.allCases.map{($0,$0.modes.first!)})
        store.configure(modes)
        func signal(_ state:ProviderTurn.State,_ count:Int?=nil,_ req:String?=nil,_ seconds:Double=0)->ProviderTurn {
            ProviderTurn(provider:.kimi,id:"/sensitive-path",start:nil,at:now.addingTimeInterval(seconds),state:state,tokens:count,requestID:req)
        }
        let permission=signal(.permission,nil,"secret-request")
        precondition(store.apply(permission,source:.log)?.notify==true && store.pending != nil)
        precondition(store.apply(permission,source:.log)==nil)
        store.acknowledge(store.pending!)
        precondition(store.pending==nil)
        precondition(store.apply(signal(.permission,nil,"another"),source:.log)?.notify==true)
        precondition(store.apply(signal(.question),source:.log)?.notify==true && store.active.count==1)
        precondition(store.apply(signal(.running,nil,nil,-2),source:.log)==nil)
        precondition(store.apply(signal(.running,25),source:.log)?.notify==false && store.pending==nil)
        precondition(store.apply(signal(.done),source:.log)?.notify==true)
        precondition(store.active.isEmpty && store.recent.count==1 && store.recent[0].tokens==nil)
        precondition(store.apply(signal(.done,743),source:.log)?.notify==false)
        precondition(store.apply(signal(.failed),source:.log)==nil && store.recent[0].tokens==743)
        precondition(store.apply(signal(.done,0),source:.window)?.item.tokens==0)
        precondition(store.apply(signal(.running,nil,nil,10),source:.hook)==nil)
        precondition(store.apply(signal(.cancelled),source:.hook)?.notify==false)
        let bytes=store.encoded()!
        precondition(bytes.range(of:Data("sensitive".utf8))==nil && bytes.range(of:Data("secret".utf8))==nil)
        let restarted=ProviderJournal()
        restarted.restore(bytes)
        restarted.configure(modes)
        precondition(restarted.apply(signal(.done,743),source:.log)==nil && restarted.recent==store.recent)
        for id in ProviderID.allCases {
            for state in [ProviderTurn.State.running,.permission,.question,.running,.failed] {
                let t=ProviderTurn(provider:id,id:"shared",start:now,at:now,state:state,tokens:state.ended ? 256:nil)
                let change=restarted.apply(t,source:.hook)
                precondition(change?.notify==(state != .running))
            }
        }
        precondition(restarted.recent.count==ProviderID.allCases.count+3)
        for i in 1...40 {
            let item=ProviderTurn(provider:.qwen,id:String(i),start:nil,at:now,state:.done)
            precondition(restarted.apply(item,source:.log)?.firstEnd==true)
        }
        precondition(restarted.recent.count==32)
        precondition(restarted.apply(signal(.running),source:.log) != nil)
        precondition(restarted.apply(signal(.cleared),source:.log)?.notify==false && restarted.active.isEmpty)
        restarted.configure([:])
        precondition(restarted.recent.isEmpty && restarted.apply(permission,source:.log)==nil)
        restarted.configure([.kimi:.plan])
        let old=signal(.done,nil,nil,-40*86400)
        precondition(restarted.seed([old,old,permission],source:.kimiWork,before:now))
        precondition(!restarted.seed([old],source:.kimiWork,before:now))
        precondition(restarted.recent.count==1 && restarted.recent[0].name=="Kimi Work" && restarted.recent[0].tokens==nil)
        precondition(restarted.seed([signal(.done,120,nil,-40*86400)],source:.kimiWork,before:now))
        precondition(restarted.recent[0].tokens==120 && restarted.pending==nil)
        print("PASS all nine task providers, reactivation and prompt dedup, delayed counts, history cap, privacy, restart and disabled source")
    }
}
