#if DEBUG
    import AppKit
    import SwiftUI

    // Exercise the actual panel against the live device list, without screen recording.
    func capturePanel(_ mixer: Mixer, at directory: URL) {
        mixer.pickingOutput = CommandLine.arguments.contains("--show-outputs")
        mixer.refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard mixer.tabs.isEmpty else { exit(1) }
            for style in [NSAppearance.Name.aqua, .darkAqua] {
                let dark = style == .darkAqua
                let root = Panel(mixer: mixer).background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, dark ? .dark : .light)
                let view = NSHostingView(rootView: root)
                view.appearance = NSAppearance(named: style)
                let window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 348, height: 400),
                    styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = view
                window.appearance = view.appearance
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
                window.setContentSize(view.fittingSize)
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(2) }
                view.cacheDisplay(in: view.bounds, to: rep)
                let file = directory.appendingPathComponent(dark ? "Dark.png" : "Light.png")
                do { try rep.representation(using: .png, properties: [:])!.write(to: file) } catch { exit(3) }
            }
            NSApp.terminate(nil)
        }
    }
#endif
