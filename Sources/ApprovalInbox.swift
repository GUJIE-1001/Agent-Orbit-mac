import AppKit

// Confine shortcuts to this one window. No global or local event monitors.
final class OrbitDashboardWindow:NSWindow {
    override func sendEvent(_ event:NSEvent) {
        if event.type == .keyDown,event.window===self,isKeyWindow,NSApp.isActive,
           NSApp.keyWindow===self,isVisible,!isMiniaturized,attachedSheet==nil,
           NSApp.modalWindow==nil,!(firstResponder is NSTextView),
           let canvas=contentView?.subviews.compactMap({$0 as? IslandView}).first,
           canvas.inboxKey(event.keyCode,flags:event.modifierFlags,repeated:event.isARepeat) {return}
        super.sendEvent(event)
    }
}

extension InteractivePrompt {
    var hookLabel:String {tr("CLI 钩子","CLI hook")+" · "+displayName}
    // Never submit an option the user could see only in truncated form.
    func visibleOptions(limit:Int,width:CGFloat,size:CGFloat)->[String] {
        let font=NSFont.systemFont(ofSize:size,weight:.semibold)
        return options.prefix(limit).filter { text in
            !text.isEmpty && !text.contains(where:{$0.isNewline}) &&
            ceil((text as NSString).size(withAttributes:[.font:font]).width)<=width
        }
    }
}

enum InboxItem:Equatable {
    case desktop(Attention),hook(InteractivePrompt),client(ProviderTask)
    var label:String {
        switch self {
        case .desktop(let req):return req.name
        case .hook(let prompt):return prompt.hookLabel
        case .client(let task):return task.name
        }
    }
    var caption:String {
        switch self {
        case .desktop(let req):return req.caption
        case .hook(let prompt):return prompt.caption
        case .client(let task):return task.status
        }
    }
    enum Action:Equatable {case allow,deny,reply,option(String),open}
    var actions:[Action] {
        switch self {
        case .desktop(.permission(let req)):
            guard req.canActInPlace else {return [.open]}
            var actions=[Action.open]
            if req.allowControl != nil {actions.append(.allow)}
            if req.denyControl != nil {actions.append(.deny)}
            return actions
        case .hook(let p) where p.kind == .permission:return [.allow,.deny]
        case .hook(let p):return p.options.prefix(3).map(Action.option)+[.reply]
        default:return [.open]
        }
    }
}

extension Controller {
    func inboxAction(_ item:InboxItem,_ action:InboxItem.Action) {
        guard presentation.mode == .window,page == .tasks,inbox.contains(item),item.actions.contains(action) else {return}
        switch (item,action) {
        case (.desktop(let item),.open):openRequest(item)
        case (.desktop(.permission(let req)),.allow),(.desktop(.permission(let req)),.deny):
            decidePermission(req,approve:action == .allow)
        case (.hook(let p),.allow):resolveInteractive(p,decision:.allow)
        case (.hook(let p),.deny):resolveInteractive(p,decision:.deny)
        case (.hook(let p),.option(let text)):resolveInteractive(p,decision:.reply(text))
        case (.hook(let p),.reply):replyToInteractive(p)
        case (.client(let task),.open):openTask(task)
        default:return
        }
    }
}

extension IslandView {
    // A redraw can put a different request under the pointer. Reject the
    // old gesture even if the replacement has an identical button layout.
    func isCurrentGesture(at point:CGPoint,clicks:Int)->Bool {
        if page == .banner || displayedPrompt != nil {
            let item=controller.notice?.interactive.map(InboxItem.hook) ?? controller.notice?.attention.map(InboxItem.desktop)
            if item != nil || displayedPrompt != nil {
                return clicks==1 && page == .banner && item==displayedPrompt
            }
        }
        if wide,page == .tasks {
            let area=r(workBody.minX,workBody.minY,workBody.width,max(displayedInboxHeight,inboxHeight))
            if area.contains(point) {
                return clicks==1 && displayedInbox==controller.inbox && displayedSelection==inboxSelection
            }
        }
        return true
    }
    var inboxCapacity:Int {workBody.height>=420 ? 3:2}
    var inboxHeight:CGFloat {
        guard wide,page == .tasks else {return 0}
        let n=min(inboxCapacity,controller.inbox.count)
        return n==0 ? 0:CGFloat(n)*46+54
    }
    var taskBody:NSRect {
        let b=workBody,dy=inboxHeight
        return r(b.minX,b.minY+dy,b.width,b.height-dy)
    }
    func selectInbox(_ index:Int) {
        let items=controller.inbox
        guard items.indices.contains(index) else {return}
        inboxSelection=items[index];needsDisplay=true
    }
    @discardableResult
    func inboxKey(_ key:UInt16,flags:NSEvent.ModifierFlags,repeated:Bool)->Bool {
        guard wide,page == .tasks,taskDetail==nil,let item=inboxSelection,
              let selected=controller.inbox.firstIndex(of:item) else {return false}
        let modifiers=flags.intersection([.command,.shift,.option,.control])
        if modifiers.isEmpty && (key==125 || key==126) {
            selectInbox(selected+(key==125 ? 1:-1));return true
        }
        guard modifiers == .command,!repeated,displayedSelection==item,displayedInbox==controller.inbox else {return false}
        let actions=item.actions
        // Confirming a question opens the editor. It never picks an option.
        if key==36 || key==76 {
            let action:InboxItem.Action=actions.contains(.allow) ? .allow:actions.contains(.reply) ? .reply:.open
            guard actions.contains(action) else {return false}
            controller.inboxAction(item,action);return true
        }
        if key==51 && actions.contains(.deny) {controller.inboxAction(item,.deny);return true}
        return false
    }
    func approvalInbox() {
        let items=controller.inbox
        displayedInbox=items;displayedInboxHeight=inboxHeight
        guard !items.isEmpty else {inboxSelection=nil;displayedSelection=nil;return}
        let selected=inboxSelection.flatMap{items.firstIndex(of:$0)} ?? 0
        inboxSelection=items[selected];displayedSelection=inboxSelection
        let capacity=min(items.count,inboxCapacity)
        let first=min(max(0,selected-capacity+1),items.count-capacity)
        let b=r(workBody.minX,workBody.minY,workBody.width,inboxHeight-14)
        pane(b)
        let x=b.minX+14
        label(tr("待处理","Inbox")+"  \(selected+1) / \(items.count)",r(x,b.minY+3,145,30),13,.semibold,gold)
        let hint=tr("↑ ↓ 选择    ⌘↩ 允许或打开    ⌘⌫ 拒绝","↑ ↓ Select    ⌘↩ Allow or open    ⌘⌫ Deny")
        label(hint,r(x+146,b.minY+3,b.width-235,30),11,.medium,sub,.right)
        for i in 0...1 {
            let index=selected+(i==0 ? -1:1)
            let box=r(b.maxX-72+CGFloat(i)*30,b.minY+3,29,30)
            symbol(i==0 ? "chevron.up":"chevron.down",box,items.indices.contains(index) ? mint:rule,10)
            if items.indices.contains(index) {tap(box){[unowned self] in selectInbox(index)}}
        }
        for i in first..<(first+capacity) {
            let item=items[i],active=i==selected
            let row=r(x-4,b.minY+34+CGFloat(i-first)*46,b.width-20,41)
            fill(row,active ? mint.withAlphaComponent(0.10):wash,10,active ? mint:rule)
            tap(row){[unowned self] in if controller.inbox.contains(item) {inboxSelection=item;needsDisplay=true}}
            var end=row.maxX-8
            let available=max(48,(row.width-215)/CGFloat(item.actions.count)-6)
            let actions:[InboxItem.Action]
            if case .hook(let prompt)=item,prompt.kind == .question {
                actions=prompt.visibleOptions(limit:3,width:available-19,size:11.5).map(InboxItem.Action.option)+[.reply]
            } else {actions=item.actions}
            for action in actions.reversed() {
                let name:String,ink:NSColor
                switch action {
                case .allow:name=tr("允许","Allow");ink=mint
                case .deny:name=tr("拒绝","Deny");ink=danger
                case .reply:name=tr("回复…","Reply…");ink=mint
                case .option(let text):name=text;ink=mint
                case .open:name=tr("打开 ↗","Open ↗");ink=sub
                }
                let width=min(available,max(56,ceil((name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:11.5,weight:.semibold)]).width)+19))
                let box=r(end-width,row.midY-13,width,26)
                end=box.minX-6
                fill(box,ink.withAlphaComponent(0.12),12,ink.withAlphaComponent(0.36))
                label(name,box.insetBy(dx:6,dy:0),11.5,.semibold,ink,.center)
                tap(box){[unowned self] in controller.inboxAction(item,action)}
            }
            label(item.label,r(x+7,row.minY+2,end-x-12,17),11.5,.semibold)
            label(item.caption,r(x+7,row.minY+19,end-x-12,19),11,.medium,sub)
        }
    }
}
