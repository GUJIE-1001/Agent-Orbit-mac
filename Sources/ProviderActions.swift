import AppKit

// An accessory app has no Edit menu to route the standard paste shortcut.
private final class KeyField:NSSecureTextField {
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask)==[.command],
           event.charactersIgnoringModifiers?.lowercased()=="v",let editor=currentEditor() {
            editor.paste(nil)
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
}

extension Controller {
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard providers.metering || providers.starting else {return .terminateNow}
        return confirmStop() ? .terminateNow:.terminateCancel
    }
    private func ask(_ title:String,_ message:String,_ action:String,option:NSButton?=nil)->Bool {
        let prompt=NSAlert()
        prompt.messageText=title
        prompt.informativeText=message
        prompt.accessoryView=option
        prompt.addButton(withTitle:action)
        prompt.addButton(withTitle:tr("取消","Cancel"))
        NSApp.activate()
        return prompt.runModal() == .alertFirstButtonReturn
    }
    func connectProvider(_ id:ProviderID,_ mode:ProviderMode) {
        providers.message=nil
        if id == .deepseek && mode != .plan && providers.metering && !confirmStop() {return}
        providers.set(id,mode)
    }
    func disableProvider(_ id:ProviderID) {
        if id == .deepseek && providers.metering && !confirmStop() {return}
        providers.set(id,nil)
    }
    func editKey(_ id:ProviderID) {
        guard id.supportsKey else {return}
        let prompt=NSAlert(),field=KeyField(frame:NSRect(x:0,y:0,width:342,height:26))
        prompt.messageText=id.source
        prompt.informativeText = id == .deepseek ? tr("密钥存入本机钥匙串，仅用于向 DeepSeek 查询余额。","The key is stored in this Mac’s Keychain and used only to check your DeepSeek balance.") : tr("密钥存入本机钥匙串，仅用于查询该服务的额度和用量。停用后仍会保留，可在此删除。","Orbit saves this key in your Mac’s Keychain to check only this service’s quota and usage. It stays there until you delete it here, even if you disable the service.")
        field.placeholderString=id == .deepseek ? "DeepSeek API Key":tr("套餐或 API Key","Plan or API key")
        if id == .workbuddy || id == .tencent {
            prompt.messageText="WorkBuddy"
            prompt.informativeText = id == .workbuddy
                ? tr("仅使用你获准用于个人积分查询的 WorkBuddy 访问令牌，保存在本机钥匙串。","Use only a WorkBuddy access token authorized for your personal credits. Saved in this Mac’s Keychain.")
                : tr("仅使用你获准用于个人积分查询的 WorkBuddy 访问令牌，保存在本机钥匙串。删除后恢复 tccli 读取。","Use only a WorkBuddy access token authorized for your personal credits. Saved to Keychain. Remove it to use tccli again.")
            field.placeholderString="WorkBuddy Access Token"
        }
        let choices=PlanLane.choices(id)
        let picker=NSPopUpButton(frame:NSRect(x:0,y:34,width:342,height:26))
        if choices.count>1 {
            let names:[String]
            switch id {
            case .kimi:names=["Kimi Code · api.kimi.com","Kimi Code · api.kimi.ai","API · api.moonshot.cn","API · api.moonshot.ai"]
            case .minimax:names=["MiniMax · api.minimaxi.com","MiniMax · api.minimax.io"]
            case .glm:names=["GLM · open.bigmodel.cn","Z.ai · api.z.ai"]
            default:names=["WorkBuddy · copilot.tencent.com","WorkBuddy · www.workbuddy.ai"]
            }
            picker.addItems(withTitles:names)
            let group=NSView(frame:NSRect(x:0,y:0,width:342,height:62))
            group.addSubview(picker)
            group.addSubview(field)
            prompt.accessoryView=group
        } else {prompt.accessoryView=field}
        prompt.addButton(withTitle:tr("保存并连接","Save and connect"))
        prompt.addButton(withTitle:tr("取消","Cancel"))
        prompt.addButton(withTitle:tr("删除密钥","Delete key"))
        prompt.window.initialFirstResponder=field
        NSApp.activate()
        let result=prompt.runModal()
        defer {field.stringValue=""}
        guard result == .alertFirstButtonReturn || result == .alertThirdButtonReturn else {return}
        let remove=result == .alertThirdButtonReturn
        let key=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        if remove && !ask(id.name,tr("仅删除星轨保存在钥匙串里的密钥。","Delete only the key saved by Agent Orbit."),tr("删除","Delete")) {return}
        let lane=choices[max(0,picker.indexOfSelectedItem)]
        guard ProviderKeys.save(remove ? nil:key,for:id,lane:lane) else {
            let alert=NSAlert()
            alert.messageText=tr("钥匙串未更新","Keychain not updated")
            alert.informativeText=tr("请检查密钥格式和钥匙串权限。","Check the key format and Keychain permissions.")
            alert.runModal()
            return
        }
        providers.credentialsChanged(id,removed:remove)
        providerSettings(id)
    }
    private func confirmStop()->Bool {
        ask(tr("停止转发？","Stop relay?"),tr("请先在客户端恢复 DeepSeek 官方地址。停止转发会中断当前请求。","Restore the official DeepSeek URL in your client first. Stopping the relay interrupts active requests."),tr("停止","Stop"))
    }
    func relayPrompt() {
        let hub=providers
        if hub.metering || hub.starting {
            if confirmStop() {hub.toggleMeter()}
            return
        }
        let option=NSButton(checkboxWithTitle:tr("每次 API 请求结束时提醒并记录用量","Log and notify after each API request"),target:nil,action:nil)
        option.state=defaults.bool(forKey:"orbit.relayRequestAlerts") ? .on:.off
        option.sizeToFit()
        guard ask(tr("开启 DeepSeek 本机转发","Enable the local DeepSeek relay"),
                  tr("仅监听本机 127.0.0.1:48921。星轨将客户端提供的 API Key 和请求转发至 api.deepseek.com，仅保存时间、状态、用量和编号摘要。转发就绪后再复制地址。退出前请先在客户端恢复官方地址。下次启动星轨将自动恢复转发。","Orbit listens only on 127.0.0.1:48921 and forwards your client’s API key and requests to api.deepseek.com. It saves only timestamps, status, usage and hashed IDs. Copy the URL once ready. Restore the official URL in your client before quitting. The relay restarts on launch."),tr("开启","Enable"),option:option) else {return}
        defaults.set(option.state == .on,forKey:"orbit.relayRequestAlerts")
        hub.message=nil
        if hub.modes[.deepseek] != .plan {hub.set(.deepseek,.plan)}
        hub.toggleMeter()
        show(.providers)
    }
    func copyURL(_ url:String) {
        guard providers.metering else {return}
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url,forType:.string)
        providers.message=tr("已复制 ","Copied ")+url
        redraw()
    }
    func importUsage() {
        let picker=NSOpenPanel()
        picker.canChooseDirectories=false
        picker.allowsMultipleSelection=false
        picker.message=tr("选择账单（ZIP、CSV）或 API 响应（JSON、JSONL）。新账单替换上次手动导入的账单。","Choose a statement (ZIP/CSV) or responses (JSON/JSONL). Replaces the last manually imported statement.")
        NSApp.activate()
        guard picker.runModal() == .OK,let url=picker.url else {return}
        if providers.modes[.deepseek] != .plan {providers.set(.deepseek,.plan)}
        providers.load(url)
        show(.providers)
    }
    func clearUsage() {
        if ask(tr("清空 DeepSeek API 记录？","Clear DeepSeek API records?"),tr("永久清空星轨保存的历史平台用量、转发、账单与响应记录。Harness 和 Claude Code 本机日志仍会显示。","Permanently deletes saved platform, relay and imported records. Local Harness and Claude Code logs remain visible."),tr("清空","Clear")) {
            providers.clearLedger()
        }
    }
}
