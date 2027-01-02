import AppKit
import ApplicationServices

extension Attention {
    var inlineQuestion:CodexQuestion? {
        guard case let .question(job,key)=self,job.agent == .openAI,job.threadID != nil,
              job.questionID==key,job.otherQuestionIDs.isEmpty,!defaults.bool(forKey:"private") else {return nil}
        return job.codexQuestion
    }

    // Only the explicit Send gesture reaches this method. No global input,
    // app activation, permission prompt, clipboard, retry or navigation fallback.
    // A successful press is not a receipt. Only the original tracker resolves it.
    func replyInPlace(_ text:String,stillPending:@escaping()->Bool,completion:@escaping(Bool)->Void) {
        let apps=NSRunningApplication.runningApplications(withBundleIdentifier:Agent.openAI.bundle)
            .filter{!$0.isTerminated && $0.activationPolicy == .regular}
        guard case let .question(job,_)=self,let thread=job.threadID,let question=inlineQuestion,
              CodexAnswerForm.validAnswer(text),apps.count==1,let app=apps.first,
              AXIsProcessTrusted(),stillPending() else {completion(false);return}
        let pid=app.processIdentifier
        PermissionObserver.queue.async {
            func current()->Bool {
                !app.isTerminated && app.processIdentifier==pid && AXIsProcessTrusted() &&
                    DispatchQueue.main.sync {self.inlineQuestion==question && stillPending()}
            }
            let ok=autoreleasepool {
                guard current(),let form=CodexAnswerForm.find(pid,thread,question),
                      current(),form.ready(pid,expected:""),
                      AXUIElementSetAttributeValue(form.field,kAXValueAttribute as CFString,text as CFString) == .success
                else {return false}
                // The client may have re-rendered or changed tasks while the
                // answer was being entered. Never clear or replace a draft.
                guard current(),CodexAnswerForm.find(pid,thread,question)==form,
                      current(),form.ready(pid,expected:text) else {return false}
                return AXUIElementPerformAction(form.submit,kAXPressAction as CFString) == .success
            }
            DispatchQueue.main.async {completion(ok)}
        }
    }
}

// Discover a dedicated form only inside a verified Codex thread. Unknown
// layouts, multiple forms, generic chat composers and partial scans fail closed.
struct CodexAnswerForm:Equatable {
    let window:AXUIElement
    let document:AXUIElement
    let thread:UUID
    let group:AXUIElement
    let prompt:AXUIElement
    let promptAttribute:String
    let field:AXUIElement
    let submit:AXUIElement
    let radios:[AXUIElement]
    let title:String
    let label:String

    static func validAnswer(_ text:String)->Bool {
        !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && text.utf8.count<=4096 &&
            !text.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) && $0 != "\n"})
    }

    static func route(_ raw:Any?,matches thread:UUID)->Bool {
        let url=(raw as? URL) ?? (raw as? String).flatMap(URL.init(string:))
        guard let url,url.user==nil,url.password==nil,url.port==nil,url.query==nil,url.fragment==nil,
              UUID(uuidString:url.lastPathComponent)==thread else {return false}
        let path=url.pathComponents
        if url.scheme=="codex",url.host=="threads",path.count==2 {return true}
        return url.scheme=="app" && url.host=="-" && path.count==3 && ["local","threads"].contains(path[1])
    }

    private static let containers:Set<String>=[kAXWindowRole,kAXScrollAreaRole,kAXSplitGroupRole,
        kAXGroupRole,kAXSheetRole,"AXDialog","AXWebArea","AXTabGroup","AXRadioGroup"]
    private static let groups:Set<String>=[kAXGroupRole,kAXSheetRole,"AXDialog"]
    private static let submitLabels:Set<String>=["submit answer","send answer","submit response","submit answers",
        "提交回答","发送回答","提交答案","提交回复","提交回覆","送出答案","傳送回答"]
    private static let fieldLabels:Set<String>=["your answer","type your answer","enter your answer","add your answer",
        "type an answer","type a response","输入回答","你的回答","输入你的回答","请输入回答","輸入回答","你的答案"]
    private static func submitLabel(_ node:AXUIElement)->String? {
        let names=Set([kAXTitleAttribute,kAXDescriptionAttribute,kAXHelpAttribute]
            .map{Access.text(node,$0).trimmingCharacters(in:.whitespacesAndNewlines).lowercased()}
            .filter{!$0.isEmpty})
        guard names.count==1,let label=names.first else {return nil}
        return submitLabels.contains(label) || ["submit","提交","送出"].contains(label) ? label:nil
    }

    private struct Element {
        let node:AXUIElement
        let role:String
        let ancestors:[AXUIElement]
    }

    static func find(_ pid:pid_t,_ thread:UUID,_ question:CodexQuestion)->Self? {
        guard let windows=Access.attr(Access.app(pid),kAXWindowsAttribute) as? [AXUIElement],
              windows.count<=5 else {return nil}
        let deadline=ProcessInfo.processInfo.systemUptime+0.75
        var result:Self?
        for window in windows {
            let match=route(Access.attr(window,kAXDocumentAttribute),matches:thread)
            var stack:[(AXUIElement,[AXUIElement],Bool)]=[(window,[],match)]
            var nodes=[Element](),visited=0
            while let (node,path,inside)=stack.popLast() {
                visited+=1
                guard visited<=210,path.count<=30,ProcessInfo.processInfo.systemUptime<deadline else {return nil}
                let role=Access.text(node,kAXRoleAttribute)
                guard !role.isEmpty else {return nil}
                var scoped=inside
                if role=="AXWebArea" {
                    scoped=route(Access.attr(node,"AXURL"),matches:thread)
                    if !scoped {continue}
                }
                if scoped {nodes.append(Element(node:node,role:role,ancestors:path))}
                guard containers.contains(role) else {continue}
                var count=0
                guard AXUIElementGetAttributeValueCount(node,kAXChildrenAttribute as CFString,&count) == .success,
                      count<=48 else {return nil}
                if count==0 {continue}
                let items=Access.children(node,limit:count)
                guard items.count==count else {return nil}
                for child in items {stack.append((child,path+[node],scoped))}
            }
            for button in nodes where button.role==kAXButtonRole {
                guard ProcessInfo.processInfo.systemUptime<deadline else {return nil}
                guard let label=submitLabel(button.node) else {continue}
                for ancestor in button.ancestors.suffix(4).reversed() {
                    guard nodes.contains(where:{$0.node==ancestor && groups.contains($0.role)}) else {break}
                    let form=nodes.filter{$0.ancestors.contains(ancestor)}
                    guard form.count<=32 else {break}
                    let fields=form.filter{$0.role==kAXTextFieldRole || $0.role==kAXTextAreaRole}
                    guard fields.count==1,let field=fields.first?.node else {continue}
                    if !submitLabels.contains(label) {
                        let names=[kAXDescriptionAttribute,kAXTitleAttribute,kAXPlaceholderValueAttribute]
                            .map{Access.text(field,$0).lowercased().trimmingCharacters(in:CharacterSet(charactersIn:".… "))}
                        guard names.contains(where:fieldLabels.contains) else {continue}
                    }
                    guard !form.contains(where:{[kAXCheckBoxRole,kAXPopUpButtonRole,"AXMenuButton","AXWebArea"].contains($0.role) ||
                        ($0.role==kAXButtonRole && $0.node != button.node && submitLabel($0.node) != nil)}) else {continue}
                    // Read a label only in this small answer form, never the chat history.
                    let labels=[ancestor,field].flatMap{node in
                        [(node,kAXTitleAttribute),(node,kAXDescriptionAttribute)]
                    } + form.filter{$0.role==kAXStaticTextRole || $0.role=="AXHeading"}.map{($0.node,kAXValueAttribute)}
                    guard let prompt=labels.first(where:{Access.text($0.0,$0.1)==question.title}) else {continue}
                    guard result==nil else {return nil}
                    let document=nodes.last{$0.role=="AXWebArea" && button.ancestors.contains($0.node)}?.node ?? window
                    let radios=form.filter{$0.role==kAXRadioButtonRole}.map(\.node)
                    result=Self(window:window,document:document,thread:thread,group:ancestor,
                                prompt:prompt.0,promptAttribute:prompt.1,field:field,submit:button.node,radios:radios,
                                title:question.title,label:label)
                    break
                }
            }
        }
        return ProcessInfo.processInfo.systemUptime<deadline ? result:nil
    }

    func ready(_ pid:pid_t,expected:String)->Bool {
        for node in [group,prompt,field,submit]+radios {
            var owner:pid_t=0
            guard AXUIElementGetPid(node,&owner) == .success,owner==pid,
                  Access.attr(node,"AXHidden") as? Bool != true,
                  let windowRef=Access.attr(node,kAXWindowAttribute),CFEqual(windowRef,window) else {return false}
        }
        guard Access.text(field,kAXSubroleAttribute) != kAXSecureTextFieldSubrole,
              Access.attr(field,"AXProtectedContent") as? Bool != true,
              Access.attr(field,kAXEnabledAttribute) as? Bool==true,
              Self.submitLabel(submit)==label else {return false}
        if expected.isEmpty {
            var writable:DarwinBoolean=false
            guard AXUIElementIsAttributeSettable(field,kAXValueAttribute as CFString,&writable) == .success,
                  writable.boolValue else {return false}
        } else {
            guard Access.attr(submit,kAXEnabledAttribute) as? Bool==true else {return false}
            // Some answer forms preselect the first suggestion. A free-text
            // reply must not send an unrelated preselected radio option.
            for radio in radios {
                guard let value=Access.attr(radio,kAXValueAttribute) as? NSNumber else {return false}
                if value.intValue != 0 {
                    let names=[kAXTitleAttribute,kAXDescriptionAttribute].map{Access.text(radio,$0)}.filter{!$0.isEmpty}
                    guard Set(names)==[expected] else {return false}
                }
            }
        }
        if let n=Access.attr(field,kAXNumberOfCharactersAttribute) as? Int,n != expected.utf16.count {return false}
        let link=Access.attr(document,document==window ? kAXDocumentAttribute:"AXURL")
        return Self.route(link,matches:thread) && Access.text(prompt,promptAttribute)==title &&
            Access.attr(field,kAXValueAttribute) as? String == expected
    }
}
