import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var bar: BarController!
    private(set) var desktop: Desktop!
    private var shortcut: PlayHotKey?
    let testing = CommandLine.arguments.contains("--smoke-test") || CommandLine.arguments.contains("--relay-test")

    func applicationDidFinishLaunching(_ notification: Notification) {
        bar = BarController(toggle:{ [weak self] in self?.desktop.toggle() },
                            show:{ [weak self] in self?.desktop.contextMenu() })
        desktop = Desktop(bar:bar, testing:testing)
        desktop.capture = MenuBarCapture.read
        bar.onChange = { [weak self] in
            if self?.testing == true { print("Display configuration changed") }
            self?.desktop.layoutChanged()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.willSleepNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self,selector:#selector(reset(_:)),name:name,object:nil)
        }
        if CommandLine.arguments.contains("--relay-test") {
            Task { @MainActor in await self.ripTest() }
        } else if testing {
            Task { @MainActor in await self.smokeTest() }
        } else {
            shortcut = PlayHotKey { [weak self] in self?.desktop.toggleRelay() }
            desktop.hasShortcut = shortcut != nil
            bar.hasShortcut = desktop.hasShortcut
        }
    }

    @objc private func reset(_ note: Notification) {
        if testing { print("Session interrupted:",note.name.rawValue) }
        desktop.layoutChanged()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        shortcut?.invalidate()
        desktop?.stop()
        bar?.shutdown()
    }
}

@main
struct BarPupApp {
    @MainActor
    static func main() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        if let arg = CommandLine.arguments.firstIndex(of:"--iconset") {
            guard arg+1 < CommandLine.arguments.count else { exit(2) }
            try exportIconset(to:URL(fileURLWithPath:CommandLine.arguments[arg+1]))
            return
        }
        if CommandLine.arguments.contains("--fixture") {
            let items = RelayFixtures.install()
            DispatchQueue.main.asyncAfter(deadline:.now()+90) { exit(0) }
            withExtendedLifetime(items) { application.run() }
            return
        }
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
