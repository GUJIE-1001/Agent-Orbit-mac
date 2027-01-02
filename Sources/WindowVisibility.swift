import AppKit

// Both rectangles use Quartz display coordinates (origin at the upper left).
// No images, window titles, document URLs or window contents are used.
struct DesktopWindow {
    let owner:pid_t
    let frame:CGRect
    let alpha:CGFloat
    init(_ owner:pid_t,_ frame:CGRect,_ alpha:CGFloat=1) {
        self.owner=owner
        self.frame=frame
        self.alpha=alpha
    }
    init?(_ record:NSDictionary) {
        guard (record[kCGWindowLayer] as? NSNumber)?.intValue == 0,
              let pid=(record[kCGWindowOwnerPID] as? NSNumber)?.int32Value,
              let box=record[kCGWindowBounds] as? NSDictionary,
              let frame=CGRect(dictionaryRepresentation:box),
              !frame.isEmpty, !frame.isInfinite else {return nil}
        self.init(pid,frame,CGFloat((record[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1))
    }
}

enum WindowVisibility {
    static func target(front:Agent?,exposed:Agent?,running:Agent?)->Agent? {
        // A minimized app may still own the menu bar. Never use focus alone.
        if let agent=exposed,agent==front {return agent}
        return running ?? exposed
    }

    static var islandScreen:NSScreen? {
        NSScreen.screens.first(where:{$0.safeAreaInsets.top>0 && $0.auxiliaryTopLeftArea != nil}) ?? NSScreen.main
    }
    static var display:CGRect {
        let n=islandScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return CGDisplayBounds(n?.uint32Value ?? CGMainDisplayID())
    }
    static var allDisplays:[CGRect] {
        let rects=NSScreen.screens.compactMap { screen -> CGRect? in
            guard let n=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {return nil}
            return CGDisplayBounds(n.uint32Value)
        }
        return rects.isEmpty ? [display]:rects
    }
    static func hasVisibleFrontWindow()->Bool {
        guard let app=NSWorkspace.shared.frontmostApplication,
              !app.isHidden,!app.isTerminated,
              let list=windows() else {return false}
        let pid=app.processIdentifier
        return list.contains { $0.owner == pid && $0.alpha > 0.01 && $0.frame.width >= 120 && $0.frame.height >= 72 }
    }
    static func clients()->[pid_t:Agent] {
        var ids=[pid_t:Agent]()
        for a in Agent.allCases {
            for app in a.runningApps() where !app.isHidden && !app.isTerminated {
                ids[app.processIdentifier]=a
            }
        }
        return ids
    }
    static func windows()->[DesktopWindow]? {
        guard let stack=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [NSDictionary] else {return nil}
        return stack.compactMap(DesktopWindow.init)
    }

    static func exposed(_ windows:[DesktopWindow],_ owners:[pid_t:Agent],on display:CGRect)->Agent? {
        // The on-screen list omits minimized windows and other Spaces, but
        // includes windows obscured by other apps. Subtract their combined area.
        var covers=[CGRect]()
        for window in windows where window.alpha > 0.01 {
            let frame=window.frame.intersection(display)
            guard !frame.isEmpty else {continue}
            if let client=owners[window.owner],
               window.frame.width>=120,window.frame.height>=72,
               hasContent(frame,behind:covers) {return client}
            if window.alpha>=0.98 {covers.append(frame)}
        }
        return nil
    }
    private static func hasContent(_ frame:CGRect,behind covers:[CGRect])->Bool {
        // Ignore hairlines left at rounded borders and during Dock animations.
        func usable(_ r:CGRect)->Bool {r.width>=8 && r.height>=8}
        guard usable(frame) else {return false}
        var pieces=[frame]
        for cover in covers where cover.intersects(frame) {
            var next=[CGRect]()
            for part in pieces {
                let overlap=part.intersection(cover)
                if overlap.isEmpty {next.append(part);continue}
                if overlap == part {continue}
                let rows=[
                    CGRect(x:part.minX,y:part.minY,width:part.width,height:overlap.minY-part.minY),
                    CGRect(x:part.minX,y:overlap.maxY,width:part.width,height:part.maxY-overlap.maxY),
                    CGRect(x:part.minX,y:overlap.minY,width:overlap.minX-part.minX,height:overlap.height),
                    CGRect(x:overlap.maxX,y:overlap.minY,width:part.maxX-overlap.maxX,height:overlap.height)
                ]
                next.append(contentsOf:rows.filter(usable))
            }
            if next.isEmpty {return false}
            pieces=next
        }
        return !pieces.isEmpty
    }
}

// Workspace events handle app and Space switches. Window notifications make
// minimize/restore responsive even when the app owning the menu bar stays the
// same. A slow fallback also catches occlusion by unrelated applications.
final class WindowTracker {
    private let queue=DispatchQueue(label:"local.island.windows",qos:.utility)
    private var owners=[pid_t:Agent]()
    private var display=CGRect.zero
    private var hooks=[pid_t:AXObserver]()
    private var pendingHooks=Set<pid_t>()
    private var monitorAX=false
    private var revision=0
    private var scanning=false
    private var again=false
    private var settle:Timer?
    private var fallback:Timer?
    private var last:Agent?
    var changed:((Agent?)->Void)?

    func refresh(accessibility:Bool) {
        let ids=WindowVisibility.clients()
        let screen=WindowVisibility.display
        let configChanged=owners != ids || screen != display || monitorAX != accessibility
        if configChanged {
            revision+=1
            owners=ids
            display=screen
            monitorAX=accessibility
            configureHooks()
        }
        settle?.invalidate()
        guard !ids.isEmpty else {
            fallback?.invalidate()
            fallback=nil
            publish(nil)
            return
        }
        scan()
        // The activation notification may precede the end of a Space slide.
        scheduleSettledCheck()
    }
    private func scheduleSettledCheck() {
        settle?.invalidate()
        guard !owners.isEmpty else {return}
        let timer=Timer(timeInterval:0.48,repeats:false){[weak self] _ in self?.scan()}
        RunLoop.main.add(timer,forMode:.common)
        settle=timer
    }
    private func scheduleFallback() {
        fallback?.invalidate()
        fallback=nil
        guard !owners.isEmpty else {return}
        let observed=hooks.count==owners.count
        let seconds:Double=observed ? (last==nil ? 6:3) : (last==nil ? 2:1.1)
        let timer=Timer(timeInterval:seconds,repeats:false){[weak self] _ in self?.scan()}
        timer.tolerance=seconds*0.15
        RunLoop.main.add(timer,forMode:.common)
        fallback=timer
    }
    private func publish(_ agent:Agent?) {
        guard last != agent else {return}
        last=agent
        changed?(agent)
    }
    private func scan() {
        guard !owners.isEmpty else {return}
        if scanning {again=true;return}
        scanning=true
        let version=revision,ids=owners,screens=WindowVisibility.allDisplays
        queue.async { [weak self] in
            autoreleasepool {
                let windows=WindowVisibility.windows()
                let result=windows.flatMap { list in
                    for screen in screens {
                        if let hit=WindowVisibility.exposed(list,ids,on:screen) {return hit}
                    }
                    return nil
                }
                let valid=windows != nil
                DispatchQueue.main.async { [weak self] in
                    guard let self=self else {return}
                    self.scanning=false
                    if valid && self.revision==version {self.publish(result)}
                    if self.again {self.again=false;self.scan()}
                    else {self.scheduleFallback()}
                }
            }
        }
    }

    private func configureHooks() {
        for pid in Array(hooks.keys) where !monitorAX || owners[pid]==nil {
            if let hook=hooks.removeValue(forKey:pid) {
                CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(hook),.commonModes)
            }
        }
        guard monitorAX else {return}
        for pid in owners.keys where hooks[pid]==nil && pendingHooks.insert(pid).inserted {
            // Registration may involve IPC to an unresponsive app. Never
            // perform it on the main thread or request permission here.
            queue.async { [weak self] in
                guard let self=self else {return}
                let hook=self.makeHook(pid)
                DispatchQueue.main.async {
                    self.pendingHooks.remove(pid)
                    guard self.monitorAX,self.owners[pid] != nil,let hook=hook else {return}
                    self.hooks[pid]=hook
                    CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(hook),.commonModes)
                }
            }
        }
    }
    private func makeHook(_ pid:pid_t)->AXObserver? {
        var observer:AXObserver?
        let status=AXObserverCreate(pid,{ _,_,_,context in
            guard let context=context else {return}
            let tracker=Unmanaged<WindowTracker>.fromOpaque(context).takeUnretainedValue()
            tracker.scheduleSettledCheck()
        },&observer)
        guard status == .success,let observer=observer else {return nil}
        let root=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root,0.12)
        let ctx=Unmanaged.passUnretained(self).toOpaque()
        var installed=false
        for name in [kAXWindowMiniaturizedNotification,kAXWindowDeminiaturizedNotification,
                     kAXFocusedWindowChangedNotification,kAXWindowCreatedNotification,
                     kAXWindowMovedNotification,kAXWindowResizedNotification] {
            let code=AXObserverAddNotification(observer,root,name as CFString,ctx)
            if code == .success && name == kAXWindowMiniaturizedNotification {installed=true}
        }
        return installed ? observer:nil
    }
    deinit {
        for hook in hooks.values {
            CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(hook),.commonModes)
        }
        settle?.invalidate()
        fallback?.invalidate()
    }
}
