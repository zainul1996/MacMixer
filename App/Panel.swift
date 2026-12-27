import AppKit
import MixerKit
import SwiftUI

struct Panel: View {
    @Bindable var mixer: Mixer
    @State private var recentOpen = false
    @State private var contentHeight: CGFloat = 160
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if mixer.settings {
                Preferences(mixer: mixer)
            } else {
                OutputPicker(mixer: mixer)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !mixer.enabled { onboarding }
                        if mixer.rows.isEmpty {
                            idle
                        } else {
                            Text("Audio sources").font(.headline)
                            ForEach(mixer.rows) { source in
                                AppRow(mixer: mixer, source: source)
                            }
                        }
                        if !mixer.recent.isEmpty {
                            DisclosureGroup("Recently active", isExpanded: $recentOpen) {
                                ForEach(mixer.recent) { source in
                                    AppRow(mixer: mixer, source: source)
                                }
                            }.font(.callout)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        GeometryReader { geo in
                            Color.clear.onChange(of: geo.size.height, initial: true) { _, height in
                                contentHeight = height
                            }
                        })
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(contentHeight, mixer.pickingOutput ? 210 : 370))
                if let solo = mixer.solo {
                    HStack {
                        Label("Solo · " + mixer.label(solo), systemImage: "headphones").lineLimit(1)
                        Spacer()
                        Button("End solo") { mixer.toggleSolo(solo) }
                    }.font(.callout).padding(12)
                } else if mixer.enabled && !mixer.priority.triggers.isEmpty {
                    HStack {
                        Image(systemName: "waveform.badge.minus").foregroundStyle(.tint)
                        Text(
                            "Priority for "
                                + mixer.priority.triggers.sorted().map(mixer.label).joined(separator: ", ")
                        )
                        .lineLimit(2)
                        Spacer()
                        Button("Undo") { mixer.undo() }
                    }.font(.callout).padding(12).background(.quaternary.opacity(0.4))
                }
            }
            if let notice = mixer.notice {
                HStack {
                    Text(notice).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark") { mixer.notice = nil }.labelStyle(.iconOnly)
                }.padding(12)
            }
            Divider()
            HStack {
                Button {
                    mixer.showSetup()
                } label: {
                    Label(
                        mixer.needsReload
                            ? "Reload Chrome extension"
                            : mixer.connected ? "Chrome connected" : "Set up Chrome",
                        systemImage: mixer.needsReload
                            ? "arrow.clockwise" : mixer.connected ? "checkmark.circle.fill" : "globe")
                }
                Spacer()
                Button("Quit MacMixer") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .font(.callout).padding(.horizontal, 16).frame(height: 42)
        }
        .frame(width: 348)
        .fixedSize(horizontal: false, vertical: true)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: mixer.expanded)
    }

    private var idle: some View {
        VStack(spacing: 6) {
            Image(systemName: "waveform").font(.title2).foregroundStyle(.secondary)
            Text("No active audio").font(.headline)
            Text("Play something to see it here.").foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 12)
    }

    private var onboarding: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Adjust apps separately").font(.headline)
            Text(
                "When you adjust an app, macOS asks for system audio access. Audio stays on this Mac and is never saved."
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Enable app volume") { mixer.setEnabled(true) }.buttonStyle(.borderedProminent)
        }
    }
}

private struct AppRow: View {
    @Bindable var mixer: Mixer
    let source: Source
    private var level: Level { mixer.levels[source.id] ?? Level() }
    private var factor: Double { mixer.factor(source.id) }
    private var isChrome: Bool { source.id == Mixer.chrome && mixer.connected }
    private var active: Bool { mixer.isLive(source.id) }
    private var priority: Bool { mixer.priority.selected.contains(source.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: source.url.path))
                    .resizable().frame(width: 24, height: 24).accessibilityHidden(true)
                Button(source.name) {
                    NSWorkspace.shared.openApplication(at: source.url, configuration: .init())
                }.lineLimit(1).buttonStyle(.plain).fontWeight(.medium).help("Open " + source.name)
                if priority { Image(systemName: "star.fill").foregroundStyle(.tint).help("Priority enabled") }
                Spacer(minLength: 0)
                if !active {
                    Text("Idle").font(.caption).foregroundStyle(.secondary)
                } else if factor != 1 && controlConfirmed {
                    Text(factor == 0 ? "Silenced" : "Lowered to 20%").font(.caption).foregroundStyle(.secondary)
                } else if case .mixing(let peak) = mixer.controls[source.id], peak > 0.0001 {
                    PeakMeter(peak: peak)
                }
                if isChrome {
                    Button(
                        mixer.expanded ? "Collapse tabs" : "Expand tabs",
                        systemImage: mixer.expanded ? "chevron.down" : "chevron.right"
                    ) {
                        mixer.expanded.toggle()
                    }.labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 20)
                }
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Options for " + source.name).disabled(!mixer.enabled)
            }
            if mixer.enabled {
                switch mixer.controls[source.id] {
                case .unavailable(let reason):
                    HStack {
                        Text("Not controlled · " + reason).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Retry") { mixer.retry(source.id) }.controlSize(.small)
                    }
                default:
                    VolumeStrip(
                        name: source.name, level: level.gain,
                        muted: level.muted && (!active || controlConfirmed),
                        mute: {
                            if NSEvent.modifierFlags.contains(.option) && active {
                                mixer.toggleSolo(source.id)
                            } else {
                                mixer.change(source.id)
                            }
                        },
                        change: { mixer.change(source.id, gain: $0) },
                        editing: { mixer.interaction = $0 ? source.id : nil }
                    )
                    .disabled(mixer.verifyingRoute && active)
                    if mixer.verifyingRoute && active {
                        Text("Checking audio route…").font(.caption).foregroundStyle(.secondary)
                    } else if mixer.controls[source.id] == .starting {
                        Text("Connecting to audio…").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if isChrome && mixer.expanded {
                ForEach(mixer.tabs) { row in
                    ChromeRow(mixer: mixer, row: row).padding(.leading, 24).padding(.top, 6)
                }
            }
        }.contextMenu { if mixer.enabled { actions } }
    }

    @ViewBuilder private var actions: some View {
        Button(mixer.solo == source.id ? "End solo" : "Solo") { mixer.toggleSolo(source.id) }
            .disabled(!active)
        Button(priority ? "Remove priority" : "Give priority") { mixer.togglePriority(source.id) }
        Button("Reset volume") { mixer.change(source.id, gain: 1) }
    }

    private var controlConfirmed: Bool {
        if case .mixing = mixer.controls[source.id] { return true }
        return false
    }
}

private struct ChromeRow: View {
    let mixer: Mixer
    let row: TabRow
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Group {
                    if let icon {
                        Image(decorative: icon, scale: 2).resizable().frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "globe").foregroundStyle(.secondary)
                    }
                }.frame(width: 24).accessibilityHidden(true)
                Button(row.tab.title) { mixer.send(.focus, row: row) }
                    .lineLimit(1).buttonStyle(.plain).help(row.tab.title)
                Spacer(minLength: 0)
                if row.tab.capability != .volume {
                    Button(
                        row.tab.muted ? "Unmute tab" : "Mute tab",
                        systemImage: row.tab.muted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                    ) {
                        mixer.send(.mute, row: row)
                    }.labelStyle(.iconOnly).buttonStyle(.plain)
                }
            }
            if row.tab.capability == .volume {
                VolumeStrip(
                    name: row.tab.title, level: row.tab.gain, muted: row.tab.muted,
                    mute: { mixer.send(.mute, row: row) },
                    change: { mixer.send(.gain, row: row, gain: $0) },
                    editing: { mixer.interaction = $0 ? Mixer.chrome : nil })
            } else {
                HStack {
                    if row.tab.capability == .permission && row.canEnable {
                        Button("Enable volume…") { mixer.send(.enable, row: row) }.buttonStyle(.link).font(
                            .callout
                        )
                        .help("Choose site access in Chrome")
                    } else {
                        Text(reason).font(.caption).foregroundStyle(.secondary)
                    }
                    if row.tab.gain != 1 {
                        Button("Reset volume") { mixer.send(.gain, row: row, gain: 1) }.controlSize(.small)
                    }
                }.padding(.leading, 32)
            }
        }
    }

    private var icon: CGImage? {
        guard let pixels = row.tab.icon, pixels.count == 32 * 32 * 4,
            let provider = CGDataProvider(data: pixels as CFData)
        else { return nil }
        return CGImage(
            width: 32, height: 32, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 128,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    private var reason: String {
        switch row.tab.capability {
        case .permission: return "Allow this site in the Chrome extension for volume."
        case .conflict: return "This player overrides volume. Mute only."
        default: return "No compatible player. Mute only."
        }
    }
}

private struct PeakMeter: View {
    let peak: Float
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let bars = min(5, max(0, Int(ceil((20 * log10(max(0.0001, min(1, peak))) + 60) / 12))))
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<5, id: \.self) { index in
                Capsule().fill(Color.accentColor.opacity(index < bars ? 0.9 : 0.16))
                    .frame(width: 2, height: CGFloat(4 + index * 2))
            }
        }.animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: bars)
            .accessibilityElement(children: .ignore).accessibilityLabel("Input signal detected")
            .help("Signal before app volume")
    }
}
