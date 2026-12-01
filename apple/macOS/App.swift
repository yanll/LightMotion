import AppKit

@main
enum LumaMacApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { application.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var effectsWindow: EffectsWindowController?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let item = NSMenuItem(); menu.addItem(item)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于光影动效", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出光影动效", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = appMenu; NSApp.mainMenu = menu
        do {
            let controller = try EffectsWindowController()
            effectsWindow = controller
            if let i = CommandLine.arguments.firstIndex(of:"--snapshot"), CommandLine.arguments.count > i+1 {
                try controller.snapshot(to: URL(fileURLWithPath: CommandLine.arguments[i+1]))
                NSApp.terminate(nil); return
            }
            controller.present()
        } catch { NSAlert(error:error).runModal(); NSApp.terminate(nil) }
    }
    // A music player can have keyboard focus while the visualization remains visible.
    func applicationDidHide(_ notification: Notification) { effectsWindow?.setActive(false) }
    func applicationDidUnhide(_ notification: Notification) { effectsWindow?.setActive(true) }
    func applicationWillTerminate(_ notification: Notification) { effectsWindow?.shutdown() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        effectsWindow?.present(); return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
