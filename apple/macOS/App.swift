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
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        let fullScreen = windowMenu.addItem(withTitle: "进入全屏幕", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.control, .command]
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu; menu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu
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
