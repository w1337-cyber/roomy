import AppKit
import SwiftUI

// Command line: `--scan` lists what would be cleared and changes nothing.
// `--selftest` checks the scanner, the guard and the cleaner on a fake home folder.
let args = CommandLine.arguments
if args.contains("--scan") { exit(Checks.scanReport()) }
if args.contains("--selftest") { exit(Checks.selftest()) }

final class BuddyPanel: NSPanel {
    init(content: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 480),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = content
    }
    override var canBecomeKey: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let buddy = Buddy()
    var panel: BuddyPanel!
    var statusItem: NSStatusItem!
    var lastNudge = Date.distantPast
    var visibility = 0

    func applicationDidFinishLaunching(_ note: Notification) {
        let host = NSHostingView(rootView: BuddyView(buddy: buddy))
        host.frame = NSRect(x: 0, y: 0, width: 380, height: 480)
        panel = BuddyPanel(content: host)
        buddy.onHide = { [weak self] in self?.hide() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: "Roomy")
        let menu = NSMenu()
        menu.addItem(withTitle: "Show Roomy", action: #selector(showFromMenu), keyEquivalent: "")
        menu.addItem(withTitle: "Check now", action: #selector(checkNow), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
        statusItem.menu = menu

        show()

        // Every 15 minutes: if space is tight, come out and say so, at most every 6 hours.
        Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.nudgeIfTight() }
        }
    }

    func nudgeIfTight() {
        buddy.refreshDisk()
        guard buddy.mood == .tight, !panel.isVisible, Date().timeIntervalSince(lastNudge) > 6 * 3600 else { return }
        lastNudge = Date()
        buddy.phase = .hello
        show()
    }

    func show() {
        visibility += 1
        guard let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: f.maxX - panel.frame.width - 8, y: f.minY + 8))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
    }

    func hide() {
        // If show() runs before the fade ends, the newer call wins and the panel stays.
        visibility += 1
        let mine = visibility
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; panel.animator().alphaValue = 0 },
                                             completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.visibility == mine else { return }
                self.panel.orderOut(nil)
            }
        })
    }

    @objc func showFromMenu() { buddy.reset(); show() }
    @objc func checkNow() { show(); buddy.scan() }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
