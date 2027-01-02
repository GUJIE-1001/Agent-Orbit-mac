import AppKit

@main
struct VisibilityTest {
    static func main() {
        let display=CGRect(x:0,y:0,width:1800,height:1169)
        let client=DesktopWindow(1,display)
        let front=DesktopWindow(4,display)
        let left=DesktopWindow(5,CGRect(x:0,y:0,width:900,height:1169))
        let right=DesktopWindow(6,CGRect(x:900,y:0,width:900,height:1169))
        let owners:[pid_t:Agent]=[1:.openAI,2:.claude,3:.gemini,7:.antigravity]
        func check(_ label:String,_ windows:[DesktopWindow],_ active:Agent?,_ job:Agent?,_ expected:Agent?) {
            let visible=WindowVisibility.exposed(windows,owners,on:display)
            let value=WindowVisibility.target(front:active,exposed:visible,running:job)
            precondition(value==expected,label)
            print("PASS",label)
        }
        check("Antigravity foreground and visible",[DesktopWindow(7,display)],.antigravity,nil,.antigravity)
        check("Antigravity does not fall back to Gemini",[DesktopWindow(7,left.frame),DesktopWindow(3,right.frame)],.antigravity,nil,.antigravity)
        check("no windows, idle",[],nil,nil,nil)
        check("minimized client still owns menu bar",[front],.openAI,nil,nil)
        check("only tiny helper remains",[DesktopWindow(2,CGRect(x:100,y:50,width:44,height:36))],.claude,nil,nil)
        check("idle foreground client",[client],.openAI,nil,.openAI)
        check("split view and non-agent in focus",[left,client],nil,nil,.openAI)
        check("fully covered",[front,client],nil,nil,nil)
        check("covered by two windows",[left,right,client],nil,nil,nil)
        check("transparent overlay",[DesktopWindow(4,display,0),client],nil,nil,.openAI)
        check("invisible client",[DesktopWindow(1,display,0)],.openAI,nil,nil)
        check("other display",[DesktopWindow(2,display.offsetBy(dx:1800,dy:0))],.claude,nil,nil)
        check("other Space while working",[],nil,.gemini,.gemini)
        check("background job, stale menu bar",[front],.openAI,.claude,.claude)
        check("foreground client beats another running task",[client],.openAI,.gemini,.openAI)
        check("running agent beats inactive visible client",[left,client],nil,.gemini,.gemini)
        check("frontmost visible client wins",[DesktopWindow(3,left.frame),client],nil,nil,.gemini)
        precondition(WindowVisibility.exposed([client],[:],on:display)==nil,"hidden application")
        if CommandLine.arguments.contains("--installed") {
            let instances=NSRunningApplication.runningApplications(withBundleIdentifier:"local.clearlove.AgentIsland")
            guard instances.count==1,let app=instances.first,
                  let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                        kCGNullWindowID) as? [NSDictionary] else {
                print("Expected one installed instance and a window server")
                exit(3)
            }
            let panels=list.compactMap{ item -> CGRect? in
                guard (item[kCGWindowOwnerPID] as? NSNumber)?.int32Value==app.processIdentifier,
                      (item[kCGWindowLayer] as? NSNumber)?.intValue==NSWindow.Level.mainMenu.rawValue+2,
                      let bounds=item[kCGWindowBounds] as? NSDictionary else {return nil}
                return CGRect(dictionaryRepresentation:bounds)
            }
            print("Visible island panels",panels.count,panels)
            if CommandLine.arguments.contains("--expect-hidden") {precondition(panels.isEmpty)}
            if CommandLine.arguments.contains("--expect-visible") {precondition(panels.count==1)}
        }
        guard CommandLine.arguments.contains("--local") else {return}
        let ids=WindowVisibility.clients()
        let screen=WindowVisibility.display
        let now=Date()
        let count=25
        for i in 0..<count {
            autoreleasepool {
                guard let stack=WindowVisibility.windows() else {print("no WindowServer info");exit(2)}
                let top=WindowVisibility.exposed(stack,ids,on:screen)
                if i==0 {
                    print("Display",screen,"running non-hidden clients",ids.count,"exposed",top?.rawValue ?? "none")
                    for w in stack where ids[w.owner] != nil {
                        print(ids[w.owner]!.rawValue,w.frame,"alpha",w.alpha)
                    }
                }
            }
        }
        print("Mean sample time (ms)",-now.timeIntervalSinceNow*1000/Double(count))
    }
}
