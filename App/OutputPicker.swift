import AppKit
import MixerKit
import SwiftUI

struct OutputPicker: View {
    @Bindable var mixer: Mixer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    mixer.pickingOutput.toggle()
                    if mixer.pickingOutput { mixer.refresh() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: mixer.output?.kind.symbol ?? "speaker.wave.2")
                            .frame(width: 30, height: 30)
                            .foregroundStyle(.tint)
                            .background(Color.accentColor.opacity(0.12), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(mixer.pendingOutput == nil ? "Sound output" : "Switching output…")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(mixer.output?.name ?? "Choose an output")
                                .lineLimit(1).truncationMode(.middle).font(.headline)
                        }
                        Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Change sound output")
                .accessibilityHint("Show connected output devices")
                Button("Settings", systemImage: "gearshape") {
                    mixer.pickingOutput = false
                    mixer.settings = true
                }
                .labelStyle(.iconOnly).buttonStyle(.plain).help("Settings").keyboardShortcut(",")
            }
            if let device = mixer.output {
                VolumeStrip(
                    name: device.name, level: device.volume, muted: device.muted == true,
                    canMute: device.canMute && device.muted != nil, canAdjust: device.canAdjust,
                    resetsOnDoubleClick: false,
                    mute: { mixer.setOutput(device) }, change: { mixer.setOutput(device, volume: $0) },
                    editing: { mixer.interaction = $0 ? "output" : nil }
                )
                .id(device.uid).disabled(mixer.pendingOutput != nil || mixer.verifyingRoute)
                if !device.canAdjust || !device.canMute {
                    Text("Some controls are managed by this device.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if mixer.pickingOutput {
                Divider()
                if let devices = mixer.outputs {
                    if devices.isEmpty {
                        Text("No connected outputs available.").foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            VStack(spacing: 2) {
                                ForEach(devices) { device in
                                    DeviceRow(
                                        device: device, selected: mixer.output?.uid == device.id,
                                        pending: mixer.pendingOutput?.target == device.id
                                    ) {
                                        mixer.select(device)
                                    }
                                }
                            }
                        }
                        .frame(height: min(198, CGFloat(devices.count * 44 - 2)))
                        .scrollBounceBehavior(.basedOnSize)
                        .disabled(mixer.pendingOutput != nil)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
                Button("Bluetooth Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                        NSWorkspace.shared.open(url)
                    }
                }.buttonStyle(.link).font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: mixer.pickingOutput)
        .padding(.horizontal, 16).padding(.vertical, 14)
    }
}

private struct DeviceRow: View {
    let device: OutputDevice
    let selected: Bool
    let pending: Bool
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: device.kind.symbol).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(device.name).lineLimit(1).truncationMode(.middle)
                    Text(device.connection).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if pending {
                    ProgressView().controlSize(.small)
                } else if selected {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                }
            }.padding(.horizontal, 8).frame(height: 42)
                .background(
                    selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(hovered ? 0.06 : 0),
                    in: RoundedRectangle(cornerRadius: 8)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovered = $0 }.help(device.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
