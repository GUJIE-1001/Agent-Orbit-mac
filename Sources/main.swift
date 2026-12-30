import AppKit
import Darwin
signal(SIGPIPE,SIG_IGN)
let app=NSApplication.shared
let controller=Controller()
app.setActivationPolicy(.accessory)
app.delegate=controller
app.run()
