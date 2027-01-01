import AppKit
import CryptoKit

let fm = FileManager.default
let host = "local.clearlove.agentisland.gemini"
let folder = "~/Library/Application Support/Agent Island/GeminiBridge"
enum InstallError: LocalizedError {
    case conflict, integrity
    var errorDescription: String? {
        switch self {
        case .conflict: return "已有文件与此安装包不匹配。请核对原安装目录和扩展版本，保留自己的文件。"
        case .integrity: return "安装包不完整，请重新下载并核对 SHA256SUMS.txt。"
        }
    }
}

func json(_ file: URL) throws -> [String:Any] {
    guard let value = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String:Any]
    else { throw InstallError.integrity }
    return value
}

func install(from src: URL, to support: URL) throws {
    let source = src.appending(path:"GeminiBridge")
    let config = try json(source.appending(path:"manifest.json"))
    guard let key = config["key"] as? String, let data = Data(base64Encoded:key),
          let version = config["version"] as? String else { throw InstallError.integrity }
    let id = String(SHA256.hash(data:data).prefix(16).flatMap {
        [Character(UnicodeScalar(97 + $0/16)), Character(UnicodeScalar(97 + $0%16))]
    })
    let expected = try String(contentsOf:src.appending(path:"extension-id.txt"), encoding:.utf8)
    guard id == expected.trimmingCharacters(in:.whitespacesAndNewlines) else { throw InstallError.integrity }
    let check = Process()
    check.executableURL = URL(fileURLWithPath:"/usr/bin/codesign")
    check.arguments = ["--verify","--strict",src.appending(path:"GeminiLink").path]
    try check.run()
    check.waitUntilExit()
    guard check.terminationStatus == 0 else { throw InstallError.integrity }
    let root = support.appending(path:"Agent Island")
    let hosts = support.appending(path:"Google/Chrome/NativeMessagingHosts")
    let bundle = root.appending(path:"GeminiBridge")
    let binary = root.appending(path:"GeminiLink")
    let manifest = hosts.appending(path:host+".json")
    let origins = ["chrome-extension://\(id)/"]
    let files = ["manifest.json","meter.js","worker.js","plans.js","turns.js"] + [16,32,48,128].map { "icons/\($0).png" }
    for file in files where !fm.isReadableFile(atPath:source.appending(path:file).path) { throw InstallError.integrity }

    func exists(_ url: URL) throws -> Bool {
        var st = stat()
        if lstat(url.path,&st) != 0 {
            if errno == ENOENT { return false }
            throw InstallError.conflict
        }
        guard st.st_uid == getuid(), (st.st_mode & S_IFMT) != S_IFLNK else { throw InstallError.conflict }
        return true
    }
    for dir in [root, support.appending(path:"Google"), support.appending(path:"Google/Chrome"), hosts] {
        if try !exists(dir) { try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]) }
    }
    for dir in [root,hosts] {
        let attr = try fm.attributesOfItem(atPath:dir.path)
        guard let mode = attr[.posixPermissions] as? Int, mode & 0o022 == 0 else { throw InstallError.conflict }
    }
    let updating = try exists(bundle)
    guard try exists(binary) == updating, try exists(manifest) == updating else { throw InstallError.conflict }
    var removeLegacyFiles=false
    if updating {
        let old = try json(bundle.appending(path:"manifest.json")), link = try json(manifest)
        guard old["key"] as? String == key, let oldVersion = old["version"] as? String,
              oldVersion.compare(version,options:.numeric) != .orderedDescending,
              link["name"] as? String == host, link["path"] as? String == binary.path,
              link["allowed_origins"] as? [String] == origins else { throw InstallError.conflict }
        removeLegacyFiles=oldVersion.hasPrefix("1.4.") && oldVersion.compare("1.4.4",options:.numeric) == .orderedAscending
    }
    // Stage only managed files. A failed upgrade restores the original files in reverse order.
    let temp = root.appending(path:".install-"+UUID().uuidString)
    try fm.createDirectory(at:temp,withIntermediateDirectories:false)
    defer { try? fm.removeItem(at:temp) }
    for dir in [bundle,bundle.appending(path:"icons")] {
        if try !exists(dir) { try fm.createDirectory(at:dir,withIntermediateDirectories:false) }
    }
    let targets = files.map { bundle.appending(path:$0) } + [binary,manifest]
    let registration: [String:Any] = ["name":host,"type":"stdio","description":"Agent Orbit Gemini usage relay",
                                      "path":binary.path,"allowed_origins":origins]
    var done = [(URL,URL?)]()
    do {
        for (i,dest) in targets.enumerated() {
            let stage = temp.appending(path:"new\(i)")
            if dest == manifest {
                try JSONSerialization.data(withJSONObject:registration,options:.prettyPrinted).write(to:stage)
            } else {
                let origin = dest == binary ? src.appending(path:"GeminiLink") : source.appending(path:files[i])
                try fm.copyItem(at:origin,to:stage)
            }
            try fm.setAttributes([.posixPermissions:dest == binary ? 0o700 : 0o600],ofItemAtPath:stage.path)
            let backup = try exists(dest) ? temp.appending(path:"old\(i)") : nil
            if let backup {
                guard try dest.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else { throw InstallError.conflict }
                try fm.copyItem(at:dest,to:backup)
            }
            guard rename(stage.path,dest.path) == 0 else { throw InstallError.conflict }
            done.append((dest,backup))
        }
        // Only 1.4.0–1.4.3 shipped these files. Stage their removal with
        // the same rollback as ordinary file replacements.
        if removeLegacyFiles {
            for name in ["deep.js","deep-frame.js","deep-page.js","deep-frame.html"] {
                let dest=bundle.appending(path:name)
                guard try exists(dest) else {continue}
                let backup=temp.appending(path:name)
                guard try dest.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true,
                      rename(dest.path,backup.path)==0 else {throw InstallError.conflict}
                done.append((dest,backup))
            }
        }
    } catch {
        for (dest,backup) in done.reversed() {
            if let backup { _ = rename(backup.path,dest.path) } else { try? fm.removeItem(at:dest) }
        }
        if !updating {
            _ = rmdir(bundle.appending(path:"icons").path)
            _ = rmdir(bundle.path)
        }
        throw error
    }
}

umask(0o077)
#if VERIFY
do {
    try install(from:URL(fileURLWithPath:CommandLine.arguments[1]),to:URL(fileURLWithPath:CommandLine.arguments[2]))
} catch { print(error.localizedDescription); exit(1) }
#else
let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps:true)
func prompt(_ title: String, _ detail: String, _ buttons: [String]) -> Bool {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = detail
    buttons.forEach { alert.addButton(withTitle:$0) }
    return alert.runModal() == .alertFirstButtonReturn
}
if prompt("Agent Orbit · Gemini", "为当前用户安装 Chrome 扩展文件和本机通信程序。已有版本将原位更新。此版本移除 DeepSeek 开放平台访问权限，保留 Gemini、订阅页额度和网页任务提醒。", ["安装或更新","取消"]) {
    do {
        try install(from:Bundle.main.resourceURL!,to:fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0])
        if prompt("文件已就位", "打开 chrome://extensions/。\n\n首次安装请开启开发者模式，点「加载已解压的扩展程序」，按 ⌘⇧G 粘贴下方目录并选择。\n\n\(folder)\n\n已有扩展只需点卡片上的「重新加载」。", ["复制目录","完成"]) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(folder,forType:.string)
        }
    } catch {
        _ = prompt("未完成安装",error.localizedDescription,["关闭"])
    }
}
#endif
