import AppKit
import ImageIO

extension RecapArt {
    private static let thumbnails:NSCache<NSString,NSImage> = {
        let cache=NSCache<NSString,NSImage>()
        cache.totalCostLimit=2*1024*1024
        cache.countLimit=16
        return cache
    }()

    // Decode at thumbnail size so the full-resolution source is not retained
    // by NSImage or the shared poster cache.
    var avatar:NSImage? {
        guard self != .chart else {return nil}
        let key="avatar-"+rawValue
        if let found=Self.thumbnails.object(forKey:key as NSString) {return found}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:160,
            kCGImageSourceShouldCacheImmediately:true]
        guard let url=Bundle.main.url(forResource:key,withExtension:self == .gpt ? "png":"jpg"),
              let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let thumb=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else {return nil}
        let size=NSSize(width:CGFloat(thumb.width)/2,height:CGFloat(thumb.height)/2)
        let image=NSImage(cgImage:thumb,size:size)
        Self.thumbnails.setObject(image,forKey:key as NSString,cost:thumb.bytesPerRow*thumb.height)
        return image
    }
}

final class OrbitProfile {
    static let choices=RecapArt.allCases.filter{$0 != .chart}
    static let key="orbit.localProfile.v1"
    static let nameLimit=20

    struct Identity:Equatable {
        let nickname:String
        let art:RecapArt

        init?(_ raw:String,_ selection:RecapArt?) {
            guard let selection,selection != .chart,let name=OrbitProfile.nickname(raw) else {return nil}
            nickname=name
            art=selection
        }
    }

    static func nickname(_ raw:String)->String? {
        guard raw.utf8.count<=256 else {return nil}
        let name=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,name.count<=nameLimit else {return nil}
        var visible=false
        for scalar in name.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control,.lineSeparator,.paragraphSeparator,.unassigned:return nil
            case .format:
                // Allow joiners used in names and compound emoji, but no
                // invisible direction overrides or embedded zero-width spaces.
                if scalar.value != 0x200C && scalar.value != 0x200D {return nil}
            case .spaceSeparator,.nonspacingMark,.enclosingMark,.spacingMark:continue
            default:
                if !scalar.properties.isDefaultIgnorableCodePoint && scalar.value != 0x2800 {visible=true}
            }
        }
        return visible ? name:nil
    }

    private let store:UserDefaults?
    private(set) var current:Identity?
    init(store:UserDefaults?) {
        self.store=store
        guard let item=store?.dictionary(forKey:Self.key),let name=item["nickname"] as? String,
              let value=item["avatar"] as? String else {return}
        current=Identity(name,RecapArt(rawValue:value))
    }
    static func local()->OrbitProfile {
        #if VERIFY
        let demo=OrbitProfile(store:nil)
        demo.current=Identity("Nova",.gpt)
        return demo
        #else
        return OrbitProfile(store:.standard)
        #endif
    }

    // One write for both fields. A missing or invalid record remains pending.
    @discardableResult func save(_ value:Identity?)->Bool {
        guard let value else {return false}
        store?.set(["nickname":value.nickname,"avatar":value.art.rawValue],forKey:Self.key)
        current=value
        return true
    }

    func edit()->Bool {
        #if VERIFY
        return false
        #else
        let pane=ProfileEditor(current:current)
        return save(pane.run())
        #endif
    }
    #if VERIFY
    func preview(_ capture:(NSView)->Void) {
        let pane=ProfileEditor(current:nil)
        pane.preview(capture)
    }
    #endif

    static func draw(_ image:NSImage,in box:NSRect) {
        let side=min(image.size.width,image.size.height)
        let source=r((image.size.width-side)/2,(image.size.height-side)/2,side,side)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn:box).addClip()
        image.draw(in:box,from:source,operation:.sourceOver,fraction:1,respectFlipped:true,
                   hints:[.interpolation:NSImageInterpolation.high.rawValue])
        NSGraphicsContext.restoreGraphicsState()
    }
}

private final class ProfileFace:NSButton {
    let art:RecapArt
    let tint:NSColor
    init(_ art:RecapArt,frame:NSRect,tint:NSColor) {
        self.art=art;self.tint=tint
        super.init(frame:frame)
        title=art.name
        isBordered=false
        isEnabled=art.avatar != nil
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel(art.name)
        setAccessibilityRole(.radioButton)
        focusRingType = .exterior
    }
    required init?(coder:NSCoder){fatalError()}
    override var isFlipped:Bool {true}
    override func draw(_ dirtyRect:NSRect) {
        let selected=state == .on
        let face=r(bounds.midX-30,6,60,60)
        if let image=art.avatar {OrbitProfile.draw(image,in:face)}
        if selected || isHighlighted {
            let outer=NSBezierPath(ovalIn:face.insetBy(dx:-3,dy:-3))
            outer.lineWidth=2.5
            tint.setStroke();outer.stroke()
            let badge=r(face.maxX-14,face.maxY-14,18,18)
            tint.setFill();NSBezierPath(ovalIn:badge).fill()
            let path=NSBezierPath()
            path.move(to:.init(x:badge.minX+4.5,y:badge.minY+9))
            path.line(to:.init(x:badge.minX+8,y:badge.minY+12.5))
            path.line(to:.init(x:badge.minX+13.8,y:badge.minY+5.8))
            path.lineCapStyle = .round;path.lineJoinStyle = .round;path.lineWidth=2
            (OrbitTheme.current.isLight ? NSColor.white:rgb(0x12161B)).setStroke();path.stroke()
        }
        let style=NSMutableParagraphStyle()
        style.alignment = .center;style.lineBreakMode = .byTruncatingTail
        (art.name as NSString).draw(in:r(0,74,bounds.width,16),withAttributes:[
            .paragraphStyle:style,.font:NSFont.systemFont(ofSize:11.5,weight:selected ? .semibold:.medium),
            .foregroundColor:selected ? tint:NSColor.secondaryLabelColor])
    }
}

// Accessory modes have no Edit menu. Keep the usual text shortcuts and
// route close requests through the same cancellation path as the Quit button.
private final class ProfilePanel:NSPanel {
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask)==[.command] {
            let key=event.charactersIgnoringModifiers?.lowercased()
            if key=="w" {performClose(nil);return true}
            if key=="q" {NSApp.terminate(nil);return true}
            if let text=firstResponder as? NSTextView {
                switch key {
                case "a":text.selectAll(nil)
                case "c":text.copy(nil)
                case "x":text.cut(nil)
                case "v":text.pasteAsPlainText(nil)
                case "z":text.undoManager?.undo()
                default:return super.performKeyEquivalent(with:event)
                }
                return true
            }
        }
        return super.performKeyEquivalent(with:event)
    }
}

private final class ProfileEditor:NSView,NSWindowDelegate,NSTextFieldDelegate {
    private let field=NSTextField()
    private let hint=NSTextField(labelWithString:"")
    private let counter=NSTextField(labelWithString:"")
    private let accept=NSButton()
    private let cancel=NSButton()
    private let first:Bool
    private var selected:RecapArt?
    private var buttons=[ProfileFace]()
    private var result:OrbitProfile.Identity?
    override var isFlipped:Bool {true}
    private var tint:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0x68E3D8)
        case .dark:return rgb(0xEE7852)
        case .warm:return rgb(0x327B29)
        case .light:return rgb(0x2563EB)
        }
    }
    private var paper:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0x101D2D)
        case .dark:return rgb(0x191B20)
        case .warm:return rgb(0xF5F3EC)
        case .light:return rgb(0xF7F9FC)
        }
    }

    init(current:OrbitProfile.Identity?) {
        first=current==nil
        selected=current?.art
        super.init(frame:r(0,0,644,506))
        wantsLayer=true
        layer?.backgroundColor=paper.cgColor
        layer?.cornerRadius=14
        let logo=NSImageView(frame:r(30,35,38,38))
        logo.image=OrbitGlyph.image(size:38,color:OrbitTheme.current.isLight ? rgb(0x111827):.white)
        addSubview(logo)
        func text(_ title:String,_ box:NSRect,_ size:CGFloat,_ weight:NSFont.Weight,
                  _ color:NSColor = .labelColor) {
            let item=NSTextField(labelWithString:title)
            item.frame=box;item.font = .systemFont(ofSize:size,weight:weight);item.textColor=color
            addSubview(item)
        }
        text(first ? tr("欢迎使用星轨","Welcome to Agent Orbit"):tr("编辑个人资料","Edit profile"),
             r(78,39,530,34),24,.semibold)
        text(tr("选择一个头像","Choose an avatar"),r(30,90,480,21),14,.semibold)
        let avatars=OrbitProfile.choices
        let columns=7
        for (i,art) in avatars.enumerated() {
            let row=i/columns,count=min(columns,avatars.count-row*columns)
            let x=(bounds.width-CGFloat(count)*84)/2+CGFloat(i%columns)*84
            let button=ProfileFace(art,frame:r(x,119+CGFloat(row)*98,84,92),tint:tint)
            button.target=self;button.action=#selector(selectAvatar(_:))
            addSubview(button);buttons.append(button)
        }
        text(tr("昵称","Nickname"),r(30,325,260,20),14,.semibold)
        counter.frame=r(450,326,163,19)
        counter.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        counter.alignment = .right
        addSubview(counter)
        field.frame=r(30,352,584,34)
        field.bezelStyle = .roundedBezel
        field.font = .systemFont(ofSize:16)
        field.cell?.usesSingleLineMode=true
        field.stringValue=current?.nickname ?? ""
        field.placeholderString=tr("输入昵称，最多 20 个字符","Enter a nickname, up to 20 characters")
        field.setAccessibilityLabel(tr("昵称","Nickname"))
        field.delegate=self
        field.target=self;field.action=#selector(confirm)
        addSubview(field)
        hint.frame=r(30,394,584,22)
        hint.font = .systemFont(ofSize:12)
        addSubview(hint)
        cancel.title=first ? tr("退出","Quit"):tr("取消","Cancel")
        cancel.action=#selector(cancelEditor)
        cancel.keyEquivalent="\u{1b}"
        cancel.frame=r(368,439,100,38)
        accept.title=first ? tr("进入星轨","Get started"):tr("保存更改","Save changes")
        accept.action=#selector(confirm)
        accept.keyEquivalent="\r"
        accept.frame=r(472,439,146,38)
        for button in [cancel,accept] {
            button.bezelStyle = .rounded;button.controlSize = .large
            button.target=self
            addSubview(button)
        }
        refresh()
    }
    required init?(coder:NSCoder){fatalError()}
    private func refresh() {
        for button in buttons {
            button.state=button.art==selected ? .on:.off
            button.setAccessibilityValue(button.state == .on)
            button.needsDisplay=true
        }
        let input=field.stringValue,name=OrbitProfile.nickname(input)
        let invalid = !input.isEmpty && name==nil
        counter.stringValue="\(input.count) / \(OrbitProfile.nameLimit)"
        counter.textColor=invalid ? .systemRed:.secondaryLabelColor
        hint.textColor=invalid ? .systemRed:.secondaryLabelColor
        hint.stringValue=invalid
            ? tr("请填写 1 至 20 个可见字符，不能换行。","Use 1–20 visible characters on one line.")
            : tr("头像和昵称仅保存在这台 Mac 上，可在独立窗口左上角修改。",
                 "Saved on this Mac only. Edit your profile at the top left of the dashboard.")
        accept.isEnabled=name != nil && selected?.avatar != nil
    }
    @objc private func selectAvatar(_ sender:ProfileFace) {
        selected=sender.art
        refresh()
    }
    func controlTextDidChange(_ obj:Notification) {refresh()}
    @objc private func confirm() {
        guard window===NSApp.modalWindow,accept.isEnabled,selected?.avatar != nil,
              let value=OrbitProfile.Identity(field.stringValue,selected) else {return}
        result=value
        NSApp.stopModal(withCode:.OK)
    }
    @objc private func cancelEditor() {
        if window===NSApp.modalWindow {NSApp.stopModal(withCode:.cancel)}
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {cancelEditor();return false}
    private func panel()->NSPanel {
        let panel=ProfilePanel(contentRect:bounds,styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed=false
        panel.hidesOnDeactivate=false
        panel.isRestorable=false
        panel.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        panel.isMovableByWindowBackground=true
        panel.title=tr("星轨个人资料","Agent Orbit profile")
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent=true
        panel.appearance=NSAppearance(named:OrbitTheme.current.isLight ? .aqua:.darkAqua)
        panel.backgroundColor=paper
        panel.contentView=self
        panel.delegate=self
        panel.initialFirstResponder=field
        panel.defaultButtonCell=accept.cell as? NSButtonCell
        panel.center()
        return panel
    }
    func run()->OrbitProfile.Identity? {
        let host=panel()
        defer {host.orderOut(nil);host.contentView=nil}
        NSApp.activate(ignoringOtherApps:true)
        host.makeKeyAndOrderFront(nil)
        return NSApp.runModal(for:host) == .OK ? result:nil
    }
    #if VERIFY
    func preview(_ capture:(NSView)->Void) {
        let host=panel()
        field.stringValue=tr("星野","Nova")
        selected = .gpt
        refresh()
        host.display()
        capture(self)
        host.contentView=nil
    }
    #endif
}
