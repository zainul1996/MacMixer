import AppKit
import MixerKit
import SwiftUI

struct Preferences: View {
    @Bindable var mixer: Mixer
    @AppStorage("hotkey") var hotkey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Back", systemImage: "chevron.left") { mixer.settings = false }
                    .labelStyle(.iconOnly).buttonStyle(.plain).keyboardShortcut(.leftArrow, modifiers: .command)
                Text("Settings").font(.headline)
            }
            Toggle("Launch at login", isOn: Binding(get: { mixer.atLogin }, set: mixer.setLogin))
            Toggle("Open mixer with ⌃⌥⌘M", isOn: $hotkey)
            Toggle("Adjust individual apps", isOn: Binding(get: { mixer.enabled }, set: mixer.setEnabled))
            Text(
                "macOS asks for system audio access when you change an app’s volume. Audio stays in memory on this Mac."
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Audio privacy settings") {
                if let url = URL(
                    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                {
                    NSWorkspace.shared.open(url)
                }
            }
            Divider()
            Text("When a priority app has an active stream").font(.headline)
            Picker("Other apps", selection: $mixer.silence) {
                Text("Lower to 20%").tag(false)
                Text("Silence").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            Text("Choose Give priority in an app’s menu. Silent streams can also trigger this rule.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Text("Chrome tabs").font(.headline)
                Spacer()
                Button(mixer.connected ? "Manage" : "Set up Chrome") { mixer.showSetup() }
            }
            if mixer.installed {
                Button("Remove Chrome helper") { mixer.setRegistration(false) }
                    .buttonStyle(.link)
                    .help("Prevents new connections. Quit MacMixer to end an existing session.")
            }
        }.padding(16)
    }
}
