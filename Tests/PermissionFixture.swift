import AppKit

// Opt-in UI smoke test. All controls belong to this off-screen fixture.
// It never activates a real agent, enters a reply or accepts permissions.
@main
struct PermissionFixture {
    static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard AXIsProcessTrusted() else {print("AX test needs a trusted test runner");exit(2)}
        let frame=NSRect(x:-6000,y:500,width:325,height:160)
        func window(_ name:String,_ buttons:[String])->NSPanel {
            let w=NSPanel(contentRect:frame,styleMask:[.titled,.nonactivatingPanel],backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false
            w.title=name
            for (i,s) in buttons.enumerated() {
                let b=NSButton(title:s,target:nil,action:nil)
                b.frame=NSRect(x:10,y:15+i*44,width:295,height:36)
                w.contentView!.addSubview(b)
            }
            w.orderFrontRegardless()
            return w
        }
        let other=window("Other",["Allow"])
        let decoy=window("Unrelated",["Deny"])
        var active:NSWindow?
        var monitor:PermissionObserver?
        var received=0
        var revisited=false
        let examples:[(Agent,[String])]=[(.openAI,["允许一次","拒绝"]),(.gemini,["Allow for this chat","Don’t allow"]),(.claude,["Allow once","Deny"])]
        func expect(_ n:Int) {
            let (agent,buttons)=examples[n]
            let name="Task \(n)"
            monitor=PermissionObserver(agent,getpid()) { requests in
                if requests.isEmpty {
                    guard received==n+1 else {print("unexpected dismissal");exit(3)}
                    print("PASS",name,"dismissal")
                    monitor=nil
                    if received==examples.count {
                        other.orderOut(nil);decoy.orderOut(nil)
                        print("PASS three clients, distinct windows and no duplicate alerts")
                        exit(0)
                    }
                    DispatchQueue.main.async {expect(n+1)}
                    return
                }
                guard received==n,requests.count==1,let item=requests.first,item.agent==agent,item.title==name,
                      Access.text(item.window,kAXTitleAttribute)==name,PermissionScan.isLive(item)
                      else {print("unexpected request");exit(4)}
                if n==0 && !revisited {
                    revisited=true
                    monitor?.update(background:false,jobs:[])
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {monitor?.update(background:true,jobs:[])}
                    return
                }
                received+=1
                print("PASS",name,agent.rawValue,"correct window")
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
                    active?.orderOut(nil);active=nil
                }
            }
            // The first window also exercises recovery when an AX event is missed.
            let task=Job(id:name,agent:agent,title:name,start:Date())
            monitor?.update(background:true,jobs:n==0 ? [task]:[])
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
                let w=window(name,buttons)
                active=w
                if n>0 {NSAccessibility.post(element:w,notification:.windowCreated)}
            }
        }
        expect(0)
        DispatchQueue.main.asyncAfter(deadline:.now()+24){print("timeout",received);exit(5)}
        app.run()
    }
}
