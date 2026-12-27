import AppKit
import Carbon.HIToolbox
import MixerKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let mixer = Mixer()
    private var setup: NSPanel?
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    // Keep the three faders recognizable at menu bar size and let macOS handle contrast.
    private static let menuIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            for (x, y): (CGFloat, CGFloat) in [(3, 11), (9, 5), (15, 12)] {
                NSBezierPath(
                    roundedRect: NSRect(x: x - 0.75, y: 1.5, width: 1.5, height: y - 4), xRadius: 0.75,
                    yRadius: 0.75
                ).fill()
                NSBezierPath(
                    roundedRect: NSRect(x: x - 0.75, y: y + 2.5, width: 1.5, height: 14 - y), xRadius: 0.75,
                    yRadius: 0.75
                ).fill()
                NSBezierPath(
                    roundedRect: NSRect(x: x - 2.5, y: y - 1.5, width: 5, height: 3), xRadius: 1, yRadius: 1
                ).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "MacMixer"
        return image
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = Self.menuIcon
        status.button?.target = self
        status.button?.action = #selector(toggle)
        status.button?.toolTip = "MacMixer"
        popover.behavior = .transient
        popover.delegate = self
        let host = NSHostingController(rootView: Panel(mixer: mixer))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(
            self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateShortcut),
            name: UserDefaults.didChangeNotification, object: nil)
        setupShortcut()
        mixer.showSetup = { [weak self] in self?.showSetup() }
        if mixer.installed, FileManager.default.fileExists(atPath: ExtensionFolder.location.path),
            let source = Bundle.main.resourceURL?.appendingPathComponent("Chrome")
        {
            do { try ExtensionFolder.prepare(from: source) } catch {
                mixer.notice = "Couldn’t update the Chrome folder. Reopen Chrome setup."
            }
        }
        mixer.start()
        if CommandLine.arguments.contains("--chrome-setup") { showSetup() }
        #if DEBUG
            if let directory = ProcessInfo.processInfo.environment["MACMIXER_SCREENSHOTS"] {
                capturePanel(mixer, at: URL(fileURLWithPath: directory))
            }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
        mixer.stop()
    }

    private func showSetup() {
        popover.performClose(nil)
        mixer.checkRegistration()
        if setup == nil {
            let window = NSPanel(
                contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "MacMixer"
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.isFloatingPanel = true
            window.level = .floating
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            setup = window
        }
        guard let setup else { return }
        let view = ChromeSetup(mixer: mixer) { [weak setup] in setup?.close() }
        setup.contentView = NSHostingView(rootView: view)
        setup.setContentSize(NSSize(width: 402, height: 526))
        if !setup.isVisible, let area = NSScreen.main?.visibleFrame {
            setup.setFrameOrigin(
                NSPoint(x: area.maxX - setup.frame.width - 24, y: area.midY - setup.frame.height / 2))
        }
        NSApp.activate()
        setup.makeKeyAndOrderFront(nil)
    }

    @objc func sleep() { mixer.suspend() }
    @objc func wake() { mixer.wake() }

    @objc func toggle() {
        guard let button = status.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        mixer.refresh()
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        mixer.pickingOutput = false
        mixer.interaction = nil
        mixer.settings = false
    }

    private func setupShortcut() {
        var type = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue().toggle()
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        updateShortcut()
    }

    @objc private func updateShortcut() {
        let enabled = UserDefaults.standard.bool(forKey: "hotkey")
        if enabled && key == nil {
            let id = EventHotKeyID(signature: 0x4D4D_4958, id: 1)
            let result = RegisterEventHotKey(
                UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey | cmdKey),
                id, GetApplicationEventTarget(), 0, &key)
            if result != noErr {
                mixer.notice = "That shortcut is already in use."
                UserDefaults.standard.set(false, forKey: "hotkey")
            }
        } else if !enabled, let key {
            UnregisterEventHotKey(key)
            self.key = nil
        }
    }
}
