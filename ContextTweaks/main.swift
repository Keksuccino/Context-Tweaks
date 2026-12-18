import Cocoa

let application = NSApplication.shared
let applicationDelegate = AppDelegate(preview: PreviewHarness.Scene(arguments: CommandLine.arguments))
application.delegate = applicationDelegate
application.setActivationPolicy(.accessory)
application.run()
