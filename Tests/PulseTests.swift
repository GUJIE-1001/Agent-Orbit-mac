#if VERIFY
extension Controller {
    func verifyPulse(_ folder:URL,_ check:(Bool,String)->Void,_ capture:(String,NSView?)->Void) {
        try! fm.createDirectory(at:folder.appendingPathComponent("v38"),withIntermediateDirectories:true)
        let previous=interactivePrompts,oldQueue=queued,oldInbox=inboxRequests
        interactivePrompts=[];queued=[];inboxRequests=[]
        defer {
            show(.tasks)
            interactivePrompts=previous;queued=oldQueue;inboxRequests=oldInbox
        }
        canvas.click(CGPoint(x:77,y:306))
        check(page == .pulse && pulse?.superview===canvas,"Pulse Galaxy mounts below Recap")
        guard let stage=pulse else {return}
        let cards:[ServiceCard]=[.native(.gemini),.native(.claude),.provider(.cursor),.provider(.grok),.provider(.deepseek)]
        func nodes()->[PulseNode] {
            cards.enumerated().map{i,card in
                let speed=[624,938,274,206,851][i]
                return PulseNode(card:card,name:card.name,detail:"\(speed) tok/s",
                                 rate:Double(speed),working:true,state:.normal)
            }
        }
        for size in [CGSize(width:726,height:560),CGSize(width:1440,height:900),CGSize(width:1800,height:1169)] {
            var valid=true
            for count in 1...19 {
                let layout=PulseLayout(size,count:count),box=CGRect(origin:.zero,size:size)
                for (i,p) in layout.points.enumerated() {
                    for panel in [CGSize(width:184,height:87),CGSize(width:204,height:175)] {
                        let spot=layout.attachment(i,panel:panel)
                        let dy=p.y-layout.center.y
                        valid = valid && (p.x-layout.center.x)*(spot.tip.x-p.x)>0 &&
                            (abs(dy)<0.01 || dy*(spot.tip.y-p.y)>0) &&
                            box.contains(spot.frame) && box.contains(spot.tip) &&
                            !spot.frame.contains(layout.center) && !spot.frame.contains(spot.tip) && !spot.frame.contains(p)
                    }
                }
            }
            check(valid,"satellites extend into the parent quadrant across 1–19 agents at "+String(Int(size.width)))
        }
        var scene=PulseScene()
        let layout=PulseLayout(CGSize(width:726,height:560),count:5)
        func lights(_ state:PulseState,_ t:Float,reduce:Bool=false)->[PulseMark] {
            var sample=nodes()
            sample[1].state=state
            scene.update(layout,nodes:sample,branch:nil,time:t,now:2,reduce:reduce)
            return scene.marks
        }
        let normal=lights(.normal,0),permission=lights(.permission,0),questionLights=lights(.question,0)
        let core=SIMD2<Float>(Float(layout.center.x),Float(layout.center.y))
        func coreMarks(_ marks:[PulseMark])->[SIMD4<Float>] {
            marks.filter{abs($0.ends.x-core.x)<0.01 && abs($0.ends.y-core.y)<0.01 && $0.glow>0}.map(\.ink)
        }
        let sampleGlow=coreMarks(normal)
        check(!sampleGlow.isEmpty && sampleGlow==coreMarks(permission) && sampleGlow==coreMarks(questionLights),
              "the core keeps its normal blue light and pulse during requests")
        let p=layout.points[1]
        var arm=PulseBranch(from:p,to:layout.attachment(1,panel:CGSize(width:184,height:87)).tip,
                            start:10,state:.permission)
        check(arm.progress(10)==0 && arm.progress(10.2)>0 && arm.progress(10.2)<1 && arm.progress(11)==1,
              "the request branch grows from its agent to its beacon")
        arm.retracting=true
        check(arm.progress(10)==1 && arm.progress(10.2)>0 && arm.progress(10.2)<1 && arm.progress(11)==0,
              "the resolved branch travels back to the same agent")
        func trunk(_ marks:[PulseMark])->[SIMD4<Float>] {
            marks.filter{abs($0.ends.z-Float(p.x))<0.01 && abs($0.ends.w-Float(p.y))<0.01 && $0.ends.x != $0.ends.z}.map(\.ink)
        }
        let regular=trunk(normal)
        let success=lights(.success,0)
        check(!regular.isEmpty && regular==trunk(permission) && regular==trunk(questionLights) &&
              regular==trunk(success) && sampleGlow==coreMarks(success),
              "permission, question and completion lights leave the core and trunk colors intact")
        func lamp(_ marks:[PulseMark])->SIMD4<Float>? {
            marks.first{abs($0.ends.x-Float(p.x))<0.01 && abs($0.ends.y-Float(p.y))<0.01 && $0.glow>0}?.ink
        }
        check(lamp(permission).map{$0.x>0.95 && $0.y<0.15}==true &&
              lamp(questionLights).map{$0.x>0.95 && $0.y>0.6}==true &&
              lamp(success).map{$0.y>0.95 && $0.x<0.15}==true,
              "permission is red, question is amber, completion is green")
        check(lamp(success)?.w != lamp(lights(.success,0.315))?.w &&
              lamp(lights(.success,0,reduce:true))==lamp(lights(.success,0.315,reduce:true)),
              "green review light pulses until review and stays steady under Reduce Motion")
        let red=trunk(lights(.failure,0)),yellow=trunk(lights(.failure,0.75))
        check(red.first.map{$0.x>0.95 && $0.y<0.15}==true && yellow.first.map{$0.x>0.95 && $0.y>0.6}==true &&
              trunk(lights(.failure,0,reduce:true))==trunk(lights(.failure,0.75,reduce:true)),
              "fault trunk alternates red and amber and remains steady under Reduce Motion")
        stage.fixture=nodes()
        stage.fixtureUsage=("4,873,630","$61.38","2,893 tok/s")
        stage.refresh();stage.render()
        print("Pulse renderer",stage.sky.accelerated ? "Metal":"Core Graphics")
        check(stage.sky.scene.marks.count>9000 && stage.nodes.count==5,"five simulated agents drive particle and ribbon geometry")
        capture("v38/galaxy-window",canvas)
        chooseLanguage(true)
        stage.refresh();stage.render()
        check(stage.accessibilityLabel()?.contains("API price")==true,"switching languages refreshes unchanged Pulse metrics")
        capture("v38/galaxy-en",canvas)
        chooseLanguage(false)
        let now=Date()
        let permit=InteractivePrompt(id:"test-a",source:"claude",kind:.permission,
            title:tr("允许读取当前项目的测试文件？","Read the project test files?"),options:[],createdAt:now)
        let question=InteractivePrompt(id:"test-b",source:"codex",kind:.question,
            title:tr("选择要验证的环境","Select an environment"),options:["Debug","Release"],createdAt:now)
        let result=ResultEvent(job:Job(id:"result",agent:.claude,title:"Test run",start:now),end:.done,at:now)
        push(.finished(result))
        stage.refresh()
        check(notice != nil && alertPanel != nil && page == .pulse && !stage.full && stage.prompt==nil &&
              stage.branch==nil && stage.reviewButtons.isEmpty && stage.nodes==nodes(),
              "embedded completion uses only the existing floating banner")
        dismissBanner()
        check(receiveInteractivePrompt(permit) && notice?.interactive==permit && alertPanel != nil,
              "embedded permission uses the normal window banner")
        stage.refresh()
        check(stage.prompt==nil && stage.branch==nil && stage.nodes==nodes(),"embedded inbox does not light a node")
        stage.expand(screen:presentation.screen,fromCompact:false)
        check(stage.full && stage.window !== presentation.main && stage.prompt?.signal == .request(.hook(permit)) &&
              notice==nil && alertPanel==nil && queued.isEmpty && stage.reviewButtons.isEmpty,
              "fullscreen takes over a live banner once without replaying a dismissed completion")
        guard let first=stage.prompt else {return}
        stage.settleBranch()
        check(!first.frame.contains(PulseLayout(stage.bounds.size,count:5).center),"permission leaves the core visible")
        check(stage.branch?.state == .permission && stage.nodes[1].state == .permission &&
              stage.nodes.filter{$0.state == .normal}.count==4 && first.frame.width<=184 &&
              stage.branch.map{$0.to.x>$0.from.x && $0.to.y<$0.from.y}==true,
              "only Claude and its upper-right permission beacon turn red")
        capture("v38/galaxy-approval",stage)
        stage.perform(first,.allow)
        let retracting=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? stage.branch==nil:stage.branch?.retracting==true
        check(!interactivePrompts.contains(permit) && retracting && stage.prompt==nil,"explicit permission retracts its signal")
        stage.settleBranch()
        check(stage.branch==nil && stage.full && page == .pulse && stage.nodes==nodes(),"resolved branch expires without leaving galaxy")
        capture("v38/galaxy-full",stage)
        stage.fixture=nil
        check(receiveInteractivePrompt(question) && notice==nil && stage.prompt?.editor != nil && stage.nodes.contains{$0.waiting && $0.card == .native(.openAI)},
              "inbox opens a question and adds its agent without a rate")
        stage.perform(first,.deny)
        guard let second=stage.prompt else {return}
        stage.perform(second,.reply)
        check(interactivePrompts==[question],"stale gestures and empty replies cannot act")
        second.editor?.stringValue="Debug"
        stage.settleBranch()
        check(stage.branch?.state == .question && stage.nodes.first{$0.card == .native(.openAI)}?.state == .question &&
              second.frame.width<=204 && second.frame.height<=175,
              "question and its satellite use yellow independently of permission")
        capture("v38/galaxy-question",stage)
        second.feedback("Checking",locked:true)
        let picker=second.subviews.compactMap{$0 as? NSPopUpButton}.first
        check(picker?.isEnabled==false && second.editor?.isEditable==false,"pending answer locks editor and choices together")
        second.feedback("Retry",locked:false)
        check(picker?.isEnabled==true && second.editor?.isEditable==true,"an unconfirmed reply can be edited before resubmission")
        stage.shrink()
        check(!stage.full && stage.superview===canvas && stage.prompt==nil && stage.branch==nil &&
              notice?.interactive==question && alertPanel != nil && queued.isEmpty,
              "exit restores the unresolved question to one banner and clears the scene")
        stage.perform(second,.reply)
        stage.refresh()
        check(interactivePrompts==[question] && queued.isEmpty && stage.prompt==nil,
              "old fullscreen action cannot submit an embedded answer or duplicate the banner")
        stage.expand(screen:presentation.screen,fromCompact:false)
        check(stage.prompt?.editor?.stringValue=="Debug" && notice==nil && queued.isEmpty && alertPanel==nil,
              "the same pending question regains its draft on fullscreen re-entry")
        guard let restored=stage.prompt else {return}
        stage.perform(second,.reply)
        check(interactivePrompts==[question] && stage.prompt===restored,"discard gestures from a replaced editor")
        check(receiveInteractivePrompt(permit) && stage.prompt===restored,"a pending editor keeps focus when another request arrives")
        stage.cycle(restored)
        if let another=stage.prompt {stage.cycle(another)}
        check(stage.prompt?.editor?.stringValue=="Debug","a draft belongs only to its pending request")
        if let panel=stage.prompt {stage.perform(panel,.reply)}
        check(interactivePrompts==[permit] && page == .pulse,"an explicit answer resolves only the selected hook")
        let followup=InteractivePrompt(id:"test-c",source:"claude",kind:.question,
            title:"Choose an environment",options:["Debug","Release"],createdAt:now)
        _=receiveInteractivePrompt(followup)
        if let first=stage.prompt {stage.cycle(first)}
        check(stage.prompt?.signal == .request(.hook(followup)) && stage.branch?.state == .question &&
              stage.nodes.first{$0.card == .native(.claude)}?.state == .question,
              "switching to a second request on the same agent keeps both lights in sync")
        cancelInteractivePrompt(followup.id)
        cancelInteractivePrompt(permit.id)
        stage.refresh()
        stage.settleBranch()
        stage.fixture=nodes()
        push(.finished(result))
        check(stage.prompt==nil && stage.branch==nil && stage.nodes[1].state == .success &&
              stage.reviewButtons.count==1 && notice==nil,"fullscreen completion only lights the review node")
        let other=ResultEvent(job:Job(id:"other",agent:.gemini,title:"Second test",start:now),end:.done,at:now)
        push(.finished(other))
        let cursor=ProviderTask(provider:.cursor,source:.hook,id:"pulse-cursor",start:now,at:now,state:.done,tokens:130,requestID:nil)
        push(.providerTask(cursor))
        stage.refresh();stage.render()
        let positions=PulseLayout(stage.bounds.size,count:cards.count).points
        check(stage.nodes.prefix(3).allSatisfy{$0.state == .success} && stage.reviewButtons.count==3 &&
              positions.prefix(3).allSatisfy{point in stage.reviewButtons.filter{$0.frame.contains(point)}.count==1} &&
              stage.prompt==nil && stage.branch==nil && notice==nil,
              "independent native and provider completions retain distinct green review targets")
        capture("v38/galaxy-complete",stage)
        let oldReview=stage.reviewButtons.first{$0.frame.contains(positions[1])}
        let fault=ResultEvent(job:Job(id:"error",agent:.claude,title:"Test run",start:now),end:.fail,at:now)
        push(.finished(fault))
        stage.settleBranch()
        oldReview?.handler?()
        check(stage.full && stage.prompt?.signal == .result(fault) && stage.nodes[1].state == .failure &&
              stage.nodes[0].state == .success && stage.nodes[2].state == .success && stage.reviewButtons.count==2,
              "failure revokes only its own stale review gesture and preserves other green lights")
        capture("v38/galaxy-failure",stage)
        if let panel=stage.prompt {stage.collapse(panel)}
        stage.settleBranch()
        check(stage.nodes[1].state == .normal && stage.branch==nil,"dismissing a resolved fault restores normal visual state")
        let currentDate=Date(),oldQuota=data.claude
        data.claude=Quota(primary:WindowLimit(left:0,reset:currentDate.addingTimeInterval(400),minutes:300),date:currentDate)
        stage.refresh()
        check(stage.nodes[1].state == .failure,"verified zero is visible during notification cooldown")
        data.claude?.date=currentDate.addingTimeInterval(-3600)
        stage.refresh()
        check(stage.nodes[1].state == .normal,"stale quota does not trigger a fault")
        data.claude=nil
        stage.refresh()
        check(stage.nodes[1].state == .normal,"absence of a reading is not a quota failure")
        check(PulseSignal(.low(.gemini,WindowLimit(left:1,reset:currentDate.addingTimeInterval(10),minutes:300)))?.state == .notice &&
              PulseSignal(.over(1))?.state == .notice && PulseSignal(.guardAlert(.init(service:cards[0],rule:.quota,value:0)))?.state == .failure,
              "low and partial quota alerts do not masquerade as an exhausted measured window")
        stage.shrink()
        data.claude=Quota(primary:WindowLimit(left:0,reset:currentDate.addingTimeInterval(400),minutes:300),date:currentDate)
        stage.refresh()
        check(stage.reviewButtons.isEmpty && notice==nil && queued.isEmpty && stage.nodes==nodes(),
              "ordinary exit clears review lights and keeps even exhausted quotas out of the scene")
        data.claude=oldQuota
        stage.expand(screen:presentation.screen,fromCompact:false)
        check(stage.reviewButtons.isEmpty && stage.prompt==nil && stage.branch==nil && stage.nodes==nodes(),
              "a new fullscreen session starts without stale prompts, faults or completions")
        push(.finished(other))
        check(receiveInteractivePrompt(permit) && stage.nodes[0].state == .success && stage.nodes[1].state == .permission,
              "an unrelated permission leaves a completed agent available for review")
        let target=stage.reviewButtons.first{$0.frame.contains(positions[0])}
        check(target?.hitTest(positions[0]) != nil,"the review button receives a pointer at the glowing center")
        target?.handler?()
        check(target != nil && !stage.full && page == .mini && interactivePrompts==[permit],
              "a green light goes straight to review without approving a different agent")
        cancelInteractivePrompt(permit.id)
        show(.tasks)
        check(pulse==nil && stage.superview==nil,"leaving the page releases the render surface")
    }
}
#endif
