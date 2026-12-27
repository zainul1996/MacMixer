import CoreAudio
import Foundation
import Render

public enum Control: Equatable {
    case direct, starting
    case mixing(Float)
    case unavailable(String)
}

private enum AudioFailure: Error {
    case format
    case status(OSStatus)
    case allocation
}

private func check(_ status: OSStatus) throws {
    if status != noErr { throw AudioFailure.status(status) }
}

private final class Channel {
    let source: Source
    let route: Output
    private var tap: ID = 0
    private var aggregate: ID = 0
    private var callback: AudioDeviceIOProcID?
    private var renderer: OpaquePointer?
    private var lastCount: UInt32 = 0
    private var lastTick = ProcessInfo.processInfo.systemUptime

    init(source: Source, route: Output) {
        self.source = source
        self.route = route
    }

    func start(_ gain: Float) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: source.processes)
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check(AudioHardwareCreateProcessTap(description, &tap))
        guard let uid = Property(tap, kAudioTapPropertyUID).string else { throw AudioFailure.format }

        let device: [String: Any] = [
            kAudioAggregateDeviceNameKey: "MacMixer",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: route.uid,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: route.uid, kAudioSubDeviceInputChannelsKey: 0] as [String: Any]
            ],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: uid, kAudioSubTapDriftCompensationKey: true] as [String: Any]
            ],
        ]
        try check(AudioHardwareCreateAggregateDevice(device as CFDictionary, &aggregate))
        try validateStreams()
        guard let state = mm_create(gain, route.rate) else { throw AudioFailure.allocation }
        renderer = state
        try check(AudioDeviceCreateIOProcID(aggregate, mm_process, UnsafeMutableRawPointer(state), &callback))
        try check(AudioDeviceStart(aggregate, callback))
        lastTick = ProcessInfo.processInfo.systemUptime
    }

    private func validateStreams() throws {
        for scope in [kAudioDevicePropertyScopeInput, outputScope] {
            let streams = Property(aggregate, kAudioDevicePropertyStreams, scope).ids
            guard streams.count == 1,
                let format = Property(streams[0], kAudioStreamPropertyVirtualFormat).read(
                    AudioStreamBasicDescription()),
                format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                format.mBitsPerChannel == 32, format.mSampleRate == route.rate,
                format.mChannelsPerFrame == 2 || (scope == outputScope && format.mChannelsPerFrame == 1),
                format.mBytesPerFrame == format.mChannelsPerFrame * 4
            else { throw AudioFailure.format }
        }
    }

    func update(_ gain: Float) throws -> Control {
        guard let renderer, !mm_failed(renderer) else { throw AudioFailure.format }
        mm_gain(renderer, gain)
        let count = mm_callbacks(renderer)
        let now = ProcessInfo.processInfo.systemUptime
        if count != lastCount {
            lastTick = now
            lastCount = count
        }
        if now - lastTick > 2 { throw AudioFailure.status(kAudioHardwareNotRunningError) }
        return count == 0 ? .starting : .mixing(mm_peak(renderer))
    }

    deinit {
        if let callback {
            AudioDeviceStop(aggregate, callback)
            AudioDeviceDestroyIOProcID(aggregate, callback)
        }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        if let renderer { mm_destroy(renderer) }
    }
}

// Confined to one serial control queue. The C render callback only sees its own state.
public final class AudioEngine {
    private var channels = [String: Channel]()
    private var errors = [String: String]()
    private var previousRoute: String?
    public init() {}
    public func stop() {
        channels.removeAll()
        errors.removeAll()
        previousRoute = nil
    }
    public func retry(_ id: String) { errors[id] = nil }

    public func apply(sources: [Source], output: Output?, gains: [String: Double]) -> [String: Control] {
        var results = [String: Control]()
        guard let output else {
            stop()
            for source in sources { results[source.id] = .unavailable("No output device") }
            return results
        }
        let route = "\(output.id)-\(output.uid)-\(output.rate)"
        if previousRoute != route {
            stop()
            previousRoute = route
        }
        let live = Set(sources.map(\.id))
        channels = channels.filter { live.contains($0.key) }
        errors = errors.filter { live.contains($0.key) }
        for source in sources {
            let key = source.id
            let gain = Float(max(0, min(1, gains[key] ?? 1)))
            if source.routedElsewhere {
                channels[key] = nil
                results[key] = .unavailable("Uses a different output")
                continue
            }
            if gain == 1 {
                channels[key] = nil
                errors[key] = nil
                results[key] = .direct
                continue
            }
            if let error = errors[key] {
                results[key] = .unavailable(error)
                continue
            }
            if channels[key]?.source != source { channels[key] = nil }
            do {
                if channels[key] == nil {
                    guard output.matchesDefault, !source.processes.isEmpty,
                        source.processes.allSatisfy({
                            Property($0, kAudioProcessPropertyDevices, outputScope).readIDs() == [output.id]
                        })
                    else {
                        results[key] = .unavailable("Checking audio route")
                        continue
                    }
                    let channel = Channel(source: source, route: output)
                    try channel.start(gain)
                    channels[key] = channel
                }
                results[key] = try channels[key]?.update(gain)
            } catch {
                channels[key] = nil
                let reason: String
                switch error {
                case AudioFailure.format: reason = "Unsupported output format"
                case AudioFailure.status(let status): reason = "Check system audio access (\(status))"
                default: reason = "Audio control failed"
                }
                errors[key] = reason
                results[key] = .unavailable(reason)
            }
        }
        return results
    }
}
