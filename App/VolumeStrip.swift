import AppKit
import SwiftUI

private final class WheelSlider: NSSlider {
    var resetsOnDoubleClick = true
    var editing: ((Bool) -> Void)?

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        if resetsOnDoubleClick && event.clickCount == 2 {
            doubleValue = 1
            sendAction(action, to: target)
            return
        }
        editing?(true)
        defer { editing?(false) }
        super.mouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.hasPreciseScrollingDeltas && abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            super.scrollWheel(with: event)
            return
        }
        guard isEnabled else { return }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX * 0.003 : event.deltaY * 0.03
        doubleValue = min(1, max(0, doubleValue + delta))
        sendAction(action, to: target)
    }
}

private struct VolumeSlider: NSViewRepresentable {
    let name: String
    let level: Double
    let resetsOnDoubleClick: Bool
    let change: (Double) -> Void
    let editing: (Bool) -> Void
    @Environment(\.isEnabled) var enabled

    final class Coordinator: NSObject {
        var change: (Double) -> Void
        var dragging = false
        init(_ change: @escaping (Double) -> Void) { self.change = change }
        @objc func update(_ sender: NSSlider) { change(sender.doubleValue) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(change) }

    func makeNSView(context: Context) -> WheelSlider {
        let view = WheelSlider(
            value: level, minValue: 0, maxValue: 1, target: context.coordinator,
            action: #selector(Coordinator.update(_:)))
        view.isContinuous = true
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: WheelSlider, context: Context) {
        let coordinator = context.coordinator
        coordinator.change = change
        view.editing = { dragging in
            coordinator.dragging = dragging
            editing(dragging)
        }
        if !coordinator.dragging { view.doubleValue = level }
        view.setAccessibilityLabel(name + " volume")
        view.setAccessibilityValueDescription(level.formatted(.percent.precision(.fractionLength(0))))
        view.isEnabled = enabled
        view.resetsOnDoubleClick = resetsOnDoubleClick
    }
}

struct VolumeStrip: View {
    let name: String
    let level: Double?
    let muted: Bool
    var canMute = true
    var canAdjust = true
    var resetsOnDoubleClick = true
    let mute: () -> Void
    let change: (Double) -> Void
    var editing: (Bool) -> Void = { _ in }

    @State private var editingPercent = false
    @State private var percent = ""
    @FocusState private var focused: Bool
    private var symbol: String {
        if muted { return "speaker.slash.fill" }
        guard let level else { return "speaker.wave.2.fill" }
        if level == 0 { return "speaker.fill" }
        return "speaker.wave.\(level < 0.34 ? 1 : level < 0.67 ? 2 : 3).fill"
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: mute) {
                Image(systemName: symbol)
                    .foregroundStyle(muted ? Color.accentColor : .primary)
                    .frame(width: 24, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canMute)
            .help((muted ? "Unmute " : "Mute ") + name)
            .accessibilityLabel((muted ? "Unmute " : "Mute ") + name)
            if let level {
                VolumeSlider(
                    name: name, level: level, resetsOnDoubleClick: resetsOnDoubleClick, change: change,
                    editing: editing
                )
                .frame(maxWidth: .infinity).frame(height: 22)
                .disabled(!canAdjust)
                .opacity(muted ? 0.48 : 1)
                if editingPercent {
                    TextField("0–100", text: $percent)
                        .focused($focused).frame(width: 40).controlSize(.small)
                        .onAppear { focused = true }
                        .onSubmit {
                            if let value = Int(percent), (0...100).contains(value) {
                                change(Double(value) / 100)
                                editingPercent = false
                            } else {
                                NSSound.beep()
                            }
                        }
                        .onExitCommand { editingPercent = false }
                        .onChange(of: focused) { _, active in if !active { editingPercent = false } }
                        .accessibilityLabel("Volume percentage for " + name)
                } else {
                    Button {
                        percent = String(Int((level * 100).rounded()))
                        editingPercent = true
                    } label: {
                        Text(level, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit().font(.callout).foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }.buttonStyle(.plain).disabled(!canAdjust).help("Enter volume from 0 to 100")
                }
            } else {
                Text("Volume unavailable").font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
        }
    }
}
