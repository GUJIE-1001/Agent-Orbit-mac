import AppKit

enum PulseSignal:Equatable {
    case request(InboxItem)
    case result(ResultEvent)
    case task(ProviderTask)
    case alert(ServiceCard,String,exhausted:Bool)

    init?(_ notice:Notice) {
        switch notice {
        case .interactive,.attention:return nil // read directly from the live inbox
        case .finished(let result):self = .result(result)
        case .providerTask(let task):
            guard task.state.ended else {return nil}
            self = .task(task)
        case .low(let agent,let limit):self = .alert(.native(agent),limit.label+" · \(limit.left)% "+tr("剩余","left"),exhausted:limit.left==0 && limit.fresh)
        case .providerLow(let id,let limit):self = .alert(.provider(id),limit.label+" · "+limit.remaining,exhausted:limit.left==0 && (limit.reset.map{$0>Date()} ?? true))
        case .over(let n):self = .alert(.native(.gemini),tr("\(n) 个模式已达限额","Limit reached in \(n) modes"),exhausted:false)
        case .guardAlert(let item):self = .alert(item.service,item.rule.title+" · "+exact(item.value)+item.rule.unit,exhausted:item.rule == .quota && item.value==0)
        }
    }
    var card:ServiceCard? {
        switch self {
        case .request(.desktop(let item)):return .native(item.agent)
        case .request(.hook(let item)):return item.card
        case .request(.client(let task)),.task(let task):return .provider(task.provider)
        case .result(let result):return .native(result.job.agent)
        case .alert(let item,_,_):return item
        }
    }
    var urgent:Bool {if case .request=self {return true};return false}
    var state:PulseState {
        switch self {
        case .request(.desktop(.permission)):return .permission
        case .request(.desktop(.question)):return .question
        case .request(.hook(let item)):return item.kind == .permission ? .permission:.question
        case .request(.client(let task)):return task.state == .permission ? .permission:.question
        case .result(let result):return result.end == .done ? .success:result.end == .fail ? .failure:.notice
        case .task(let task):return task.state == .done ? .success:task.state == .failed ? .failure:.notice
        case .alert(_,_,let exhausted):return exhausted ? .failure:.notice
        }
    }
    var shortTitle:String {
        let client:String
        if case .request(.hook(let hook))=self {client=hook.displayName.hasSuffix(" CLI") ? hook.displayName:hook.displayName+" CLI"}
        else {client=card?.name ?? name}
        switch state {
        case .permission:return client+tr(" · 授权"," · Permission")
        case .question:return client+tr(" · 提问"," · Question")
        default:return client+" · "+heading
        }
    }
    var name:String {
        switch self {
        case .request(.hook(let prompt)):return prompt.displayName+" · CLI"
        case .request(let item):return item.label
        case .task(let task):return task.name
        case .result(let result):return result.job.app
        case .alert(let card,_,_):return card.name
        }
    }
    var heading:String {
        switch self {
        case .request(.desktop(let item)):return item.headline
        case .request(.hook(let prompt)):return prompt.headline
        case .request(.client(let task)),.task(let task):return task.status
        case .result(let result):return result.end.label
        case .alert(_,_,let exhausted):return exhausted ? tr("额度耗尽","Quota exhausted"):tr("用量提醒","Usage alert")
        }
    }
    var message:String {
        switch self {
        case .request(.desktop(let item)):return item.inlineQuestion?.title ?? item.caption
        case .request(let item):return item.caption
        case .task(let task):return task.tokens.map{exact($0)+" tokens"} ?? hm(task.at)
        case .result(let result):return result.job.displayTitle
        case .alert(_,let text,_):return text
        }
    }
    var answers:[String]? {
        switch self {
        case .request(.desktop(let item)):return item.inlineQuestion?.options
        case .request(.hook(let prompt)) where prompt.kind == .question:return prompt.options
        default:return nil
        }
    }
    var actions:[InboxItem.Action] {
        switch self {
        case .request(let item):return item.actions
        default:return [.open]
        }
    }
}

final class PulseButton:NSButton {
    var handler:(()->Void)?
    init(_ title:String,frame:NSRect,color:NSColor,icon:String?=nil,action:@escaping()->Void) {
        super.init(frame:frame)
        self.handler=action
        target=self;self.action=#selector(run)
        isBordered=false;wantsLayer=true
        layer?.backgroundColor=color.withAlphaComponent(0.13).cgColor
        layer?.cornerRadius=min(10,frame.height/2)
        layer?.cornerCurve = .continuous
        if let icon {
            image=NSImage(systemSymbolName:icon,accessibilityDescription:title)
            contentTintColor=color
            imagePosition = .imageOnly
            toolTip=title
        } else {
            attributedTitle=NSAttributedString(string:title,attributes:[.foregroundColor:color,.font:NSFont.systemFont(ofSize:12,weight:.semibold)])
        }
        setAccessibilityLabel(title)
    }
    @objc private func run() {
        if let e=NSApp.currentEvent,(e.type == .leftMouseDown || e.type == .leftMouseUp),e.clickCount>1 {return}
        handler?()
    }
    required init?(coder:NSCoder){fatalError()}
}

// The callback retains the displayed request identity, never just a screen
// location. Editing, explicit submission and resolution are separate states.
final class PulsePrompt:NSView {
    override var isFlipped:Bool {true}
    let signal:PulseSignal
    private(set) var editor:NSTextField?
    private let titleLabel=NSTextField(labelWithString:"")
    let pager=NSTextField(labelWithString:"")
    private var next:PulseButton?
    private var submitButtons=[PulseButton]()
    private var choices:NSPopUpButton?
    private var status:NSTextField?
    private let accent:NSColor
    weak var owner:PulseStage?
    private let font=NSFont.systemFont(ofSize:12,weight:.medium)
    // A soft scrim behind the type lets the action pills float above the
    // stars without another opaque window or heavy rectangular outline.
    override func draw(_ dirtyRect:NSRect) {
        guard let ctx=NSGraphicsContext.current?.cgContext else {return}
        ctx.saveGState()
        ctx.translateBy(x:bounds.midX,y:bounds.midY)
        ctx.scaleBy(x:bounds.width/2,y:bounds.height/2)
        let ink=rgb(0x040B18)
        let colors=[ink.withAlphaComponent(0.90).cgColor,ink.withAlphaComponent(0.69).cgColor,ink.withAlphaComponent(0).cgColor] as CFArray
        if let fade=CGGradient(colorsSpace:nil,colors:colors,locations:[0,0.63,1]) {
            ctx.drawRadialGradient(fade,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
        }
        ctx.restoreGState()
    }
    init(_ item:PulseSignal,stage:PulseStage,width:CGFloat) {
        signal=item;owner=stage
        accent=rgb(item.state.ink)
        super.init(frame:r(0,0,width,86))
        wantsLayer=true
        layer?.shadowColor=NSColor.black.cgColor;layer?.shadowRadius=3
        layer?.shadowOpacity=0.80;layer?.shadowOffset=CGSize(width:0,height:-1)
        let mark:String
        switch item.state {
        case .permission:mark="lock.fill"
        case .question:mark="bubble.left.fill"
        case .failure:mark="exclamationmark.triangle.fill"
        case .success:mark="checkmark.circle.fill"
        default:mark="bell.fill"
        }
        let icon=NSImageView(frame:r(5,4,12,12))
        icon.image=NSImage(systemSymbolName:mark,accessibilityDescription:item.heading)
        icon.contentTintColor=accent
        addSubview(icon)
        titleLabel.stringValue=item.shortTitle
        titleLabel.frame=r(21,3,width-48,16)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.font=NSFont.systemFont(ofSize:11,weight:.semibold)
        titleLabel.textColor=accent
        titleLabel.toolTip=item.name+" · "+item.heading
        addSubview(titleLabel)
        pager.frame=r(width-80,2,37,16);pager.textColor=rgb(0xC5D1E6);pager.alignment = .center
        pager.font=NSFont.monospacedDigitSystemFont(ofSize:10,weight:.medium);addSubview(pager)
        let advance=PulseButton(tr("下一条","Next"),frame:r(width-42,0,20,20),color:accent,icon:"chevron.right"){[weak self] in
            guard let self else {return}
            self.owner?.cycle(self)
        }
        addSubview(advance);next=advance
        let close=PulseButton(tr("收起","Collapse"),frame:r(width-20,0,20,20),color:rgb(0xB6C5DA),icon:"xmark"){[weak self] in
            guard let self else {return}
            self.owner?.collapse(self)
        }
        close.image=close.image?.withSymbolConfiguration(.init(pointSize:9,weight:.medium))
        close.layer?.backgroundColor=NSColor.clear.cgColor
        addSubview(close)
        let detail=NSTextField(wrappingLabelWithString:item.message)
        detail.font=font;detail.textColor=rgb(0xE2EEFC)
        detail.preferredMaxLayoutWidth=width-10
        let height=min(66,max(17,ceil(detail.intrinsicContentSize.height)+1))
        detail.frame=r(4,21,width-8,height)
        detail.maximumNumberOfLines=4;detail.lineBreakMode = .byTruncatingTail;detail.toolTip=item.message
        addSubview(detail)
        var y=detail.frame.maxY+5
        if let options=item.answers {
            let base=NSView(frame:r(4,y,width-8,25))
            base.wantsLayer=true
            base.layer?.backgroundColor=rgb(0x152338,0.87).cgColor
            base.layer?.cornerRadius=12.5
            base.layer?.borderWidth=0.6
            base.layer?.borderColor=accent.withAlphaComponent(0.35).cgColor
            addSubview(base)
            let field=NSTextField(frame:r(13,y+4,width-(options.isEmpty ? 26:47),18))
            field.isBordered=false;field.drawsBackground=false
            field.placeholderString=options.isEmpty ? tr("输入回答","Type a reply"):tr("输入或选择回答","Type or pick a reply")
            field.font=font
            field.maximumNumberOfLines=1
            field.cell?.isScrollable=true
            field.focusRingType = .none
            editor=field
            if !options.isEmpty {
                // A menu shows the complete options. Selection only fills
                // the draft, a separate Send click is always required.
                let pick=NSPopUpButton(frame:r(width-32,y,26,25),pullsDown:true)
                pick.isBordered=false
                pick.addItem(withTitle:"")
                pick.toolTip=tr("选择回答","Choose an answer")
                pick.setAccessibilityLabel(pick.toolTip)
                pick.contentTintColor=accent
                (pick.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
                pick.item(at:0)?.image=NSImage(systemSymbolName:"chevron.down",accessibilityDescription:pick.toolTip)?
                    .withSymbolConfiguration(.init(pointSize:10,weight:.semibold))
                for option in options {
                    let entry=NSMenuItem(title:option,action:#selector(pickAnswer(_:)),keyEquivalent:"")
                    entry.target=self
                    pick.menu?.addItem(entry)
                }
                choices=pick;addSubview(pick)
            }
            addSubview(field);y+=30
        }
        var buttons=[(String,InboxItem.Action)]()
        if item.actions.contains(.open) {buttons.append((tr("打开 ↗","Open ↗"),.open))}
        if item.actions.contains(.deny) {buttons.append((tr("拒绝","Deny"),.deny))}
        if item.actions.contains(.allow) {buttons.append((tr("允许","Allow"),.allow))}
        if editor != nil {buttons.append((tr("发送","Send"),.reply))}
        let stride=min(79,(width-2)/CGFloat(max(1,buttons.count)))
        for (i,pair) in buttons.enumerated() {
            let (title,action)=pair
            let primary=action == .allow || action == .reply || buttons.count==1
            let control=PulseButton(title,frame:r(5+CGFloat(i)*stride,y,stride-6,23),
                                    color:primary ? rgb(0xF5FAFF):rgb(0xCBD9E8)){[weak self] in
                guard let self else {return}
                self.owner?.perform(self,action)
            }
            control.layer?.cornerRadius=11.5
            control.layer?.borderWidth=0.65
            control.layer?.borderColor=(primary ? accent:rgb(0x9ABBD0)).withAlphaComponent(primary ? 0.60:0.31).cgColor
            control.layer?.backgroundColor=primary ? accent.withAlphaComponent(0.18).cgColor:rgb(0x1C3044,0.65).cgColor
            addSubview(control)
            if action != .open {submitButtons.append(control)}
        }
        setFrameSize(NSSize(width:width,height:y+26))
    }
    @objc private func pickAnswer(_ sender:NSMenuItem) {
        if editor?.isEditable==true {editor?.stringValue=sender.title}
    }
    func updatePage(_ index:Int,_ count:Int) {
        titleLabel.frame.size.width=bounds.width-(count>1 ? 101:43)
        pager.stringValue=count>1 ? "\(index+1)/\(count)":""
        next?.isHidden=count<2
    }
    func feedback(_ text:String,locked:Bool) {
        submitButtons.forEach{$0.isEnabled = !locked}
        choices?.isEnabled = !locked
        editor?.isEditable = !locked
        if let status {status.stringValue=text;return}
        let note=NSTextField(labelWithString:text)
        note.font=NSFont.systemFont(ofSize:11);note.textColor=accent
        note.frame=r(4,bounds.height+1,bounds.width-8,18);note.toolTip=text
        addSubview(note);status=note
        setFrameSize(NSSize(width:bounds.width,height:bounds.height+22))
    }
    required init?(coder:NSCoder){fatalError()}
}
