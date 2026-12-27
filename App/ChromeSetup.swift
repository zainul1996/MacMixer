import AppKit
import MixerKit
import SwiftUI

struct ChromeSetup: View {
    let mixer: Mixer
    let close: () -> Void
    @State private var ready = false
    @State private var feedback: String?
    @State private var failure: String?
    @State private var addressCopied = false
    @State private var showingHelp = false
    private let instructions =
        "Choose Load unpacked in Chrome. Press ⇧⌘G, paste the folder path, press Return, then choose Select."
    private let folder = ExtensionFolder.location

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mixer.connected ? "Chrome is connected" : "Connect Chrome")
                        .font(.title2.weight(.semibold))
                    Text("Control individual tabs from your menu bar.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }.padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if mixer.needsReload {
                        step(1, "Reload MacMixer in Chrome") {
                            Text(
                                "Open Extensions → Manage Extensions. Click the circular reload arrow on MacMixer. Your site permissions stay in Chrome."
                            )
                            Button("Copy chrome://extensions & switch") { switchToChrome() }
                            if addressCopied { Text("Press ⌘T, ⌘V, then Return in Chrome.") }
                        }
                    } else if mixer.connected {
                        step(1, "Play a video or song") {
                            Text(
                                "Open MacMixer in the menu bar and expand Google Chrome to see your tabs. Click a tab’s speaker to mute it."
                            )
                        }
                        step(2, "Enable volume on a site") {
                            Text(
                                "Click Enable volume under the tab, then Allow on this site. For temporary access, open MacMixer from the Chrome toolbar and choose Just this tab."
                            )
                        }
                        Label(
                            "Choose Manage access in the extension to enable all sites or remove access. Mute always works without site access.",
                            systemImage: "hand.raised"
                        )
                        .font(.callout).foregroundStyle(.secondary)
                    } else if !ready {
                        step(1, "Prepare the Chrome extension") {
                            Text(
                                "MacMixer will set up a local helper and put the extension in a folder you can drag into Chrome."
                            )
                            Button("Prepare extension") { prepare() }
                                .buttonStyle(.borderedProminent).controlSize(.large)
                        }
                        Text("You’ll confirm installation in Chrome. Your audio stays on this Mac.")
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        step(1, "Open the Extensions page") {
                            Text(
                                "In Chrome, click the puzzle piece → Manage Extensions. Or paste the address below."
                            )
                            Button(
                                addressCopied
                                    ? "Address copied · Switch to Chrome" : "Copy chrome://extensions & switch"
                            ) {
                                switchToChrome()
                            }
                            .buttonStyle(.borderedProminent)
                            if addressCopied {
                                Text("Press ⌘T, ⌘V, then Return in Chrome.").font(.callout).fontWeight(.medium)
                            }
                        }
                        step(2, "Turn on Developer mode") {
                            Text("Use the switch at the top right of that page.")
                        }
                        step(3, "Drag this folder onto the page") {
                            HStack {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path)).resizable()
                                    .frame(width: 34, height: 34)
                                Text("MacMixer for Chrome").fontWeight(.medium)
                                Spacer()
                                Image(systemName: "hand.draw").foregroundStyle(.secondary)
                            }
                            .padding(10)
                            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10).strokeBorder(
                                    Color.accentColor.opacity(0.5),
                                    style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
                            )
                            .overlay(FolderDrag(url: folder))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("MacMixer for Chrome extension folder")
                            .accessibilityHint("Drag to Chrome or use Copy folder path below.")
                            HStack(spacing: 14) {
                                Button("Show in Finder") { reveal() }
                                Button("Copy folder path") { copyPath() }
                            }.buttonStyle(.link)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }.scrollBounceBehavior(.basedOnSize)
            if let message = failure ?? feedback {
                HStack(alignment: .top) {
                    Image(systemName: failure == nil ? "info.circle" : "exclamationmark.triangle")
                    Text(message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Dismiss", systemImage: "xmark") {
                        feedback = nil
                        failure = nil
                    }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                }.font(.callout).padding(12).background(.quaternary.opacity(0.45))
            }
            Divider()
            HStack {
                Image(systemName: mixer.connected ? "checkmark.circle.fill" : "circle.dotted")
                    .foregroundStyle(mixer.connected ? Color.green : .secondary)
                Text(mixer.connected ? "Connected" : ready ? "Waiting for Chrome" : "Setup required")
                    .font(.callout)
                Spacer()
                if ready && !mixer.connected {
                    Button("Help") { showingHelp.toggle() }.buttonStyle(.link)
                        .popover(isPresented: $showingHelp) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Can’t drag the folder?").font(.headline)
                                Text(instructions)
                                Button("Copy folder path") {
                                    showingHelp = false
                                    copyPath()
                                }
                                Divider()
                                Text("Already added it?").font(.headline)
                                Text(
                                    "Make sure MacMixer is on in Chrome’s Extensions page. Click the puzzle piece, then MacMixer to reconnect."
                                )
                            }.fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 300)
                        }
                }
                Button(mixer.connected ? "Done" : "Later", action: close)
                    .keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 20).frame(height: 52)
        }
        .frame(width: 402, height: 526)
        .onAppear { if mixer.installed && !mixer.connected { prepare() } }
        .onChange(of: mixer.connected) { _, connected in
            failure = nil
            feedback = nil
            if !connected && mixer.installed { prepare() }
        }
    }

    private func step<Content: View>(_ index: Int, _ title: String, @ViewBuilder content: () -> Content)
        -> some View
    {
        HStack(alignment: .top, spacing: 11) {
            Text(String(index)).font(.callout.weight(.semibold)).foregroundStyle(.tint)
                .frame(width: 22, height: 22).background(Color.accentColor.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.headline).padding(.top, 2)
                content().fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func prepare() {
        failure = nil
        do {
            guard let source = Bundle.main.resourceURL?.appendingPathComponent("Chrome") else {
                throw CocoaError(.fileNoSuchFile)
            }
            try ExtensionFolder.prepare(from: source)
            if !mixer.installed { mixer.setRegistration(true) }
            ready = mixer.installed
            if !ready {
                failure =
                    "Couldn’t register the helper. Check access to Chrome’s Application Support folder and try again."
            }
        } catch {
            failure = "Couldn’t prepare the extension. " + error.localizedDescription
        }
    }

    private func copy(_ text: String) -> Bool {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        return clipboard.setString(text, forType: .string)
    }

    private func switchToChrome() {
        failure = nil
        feedback = nil
        addressCopied = copy("chrome://extensions/")
        guard addressCopied else {
            failure = "Enter chrome://extensions/ in Chrome’s address bar."
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Mixer.chrome) else {
            failure = "Google Chrome isn’t installed. You can still adjust app volume."
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
            if error != nil { failure = "Open Google Chrome, then paste the copied address." }
        }
    }

    private func reveal() {
        failure = nil
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) else {
            ready = false
            failure = "The extension folder is missing. Prepare it again."
            return
        }
        let parent = folder.deletingLastPathComponent()
        if NSWorkspace.shared.selectFile(folder.path, inFileViewerRootedAtPath: parent.path)
            || NSWorkspace.shared.open(parent)
        {
            feedback = "Drag MacMixer for Chrome from Finder to the Extensions page."
        } else {
            feedback = "Finder couldn’t open the folder. Use Copy folder path instead."
        }
    }

    private func copyPath() {
        failure = nil
        addressCopied = false
        feedback = copy(folder.path) ? "Folder path copied. " + instructions : instructions + "\n" + folder.path
    }
}

/// Supply a file URL to Chromium's native drop target, rather than a text URL.
private struct FolderDrag: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> DragView { DragView(url: url) }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView, NSDraggingSource {
        let url: URL
        init(url: URL) {
            self.url = url
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseDragged(with event: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let p = convert(event.locationInWindow, from: nil)
            item.setDraggingFrame(
                NSRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48),
                contents: NSWorkspace.shared.icon(forFile: url.path))
            beginDraggingSession(with: [item], event: event, source: self)
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
            -> NSDragOperation
        { .copy }
    }
}
