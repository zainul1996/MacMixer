import AppKit
import CoreAudio
import LocalPeer

typealias ID = AudioObjectID
let outputScope = kAudioDevicePropertyScopeOutput

struct Property {
    let object: ID
    let address: AudioObjectPropertyAddress

    init(
        _ object: ID, _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) {
        self.object = object
        address = .init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    var writable: Bool {
        var address = address
        var flag = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(object, &address, &flag) == noErr && flag.boolValue
    }

    func read<T>(_ initial: T) -> T? {
        var address = address
        var size = UInt32(MemoryLayout<T>.size)
        var value = initial
        let status = withUnsafeMutableBytes(of: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!)
        }
        return status == noErr && size == MemoryLayout<T>.size ? value : nil
    }

    func write<T>(_ value: T) -> Bool {
        var address = address
        return writable
            && withUnsafeBytes(of: value) {
                AudioObjectSetPropertyData(object, &address, 0, nil, UInt32($0.count), $0.baseAddress!) == noErr
            }
    }

    var string: String? {
        let result = read(Optional<Unmanaged<CFString>>.none)
        return result.flatMap { $0?.takeRetainedValue() as String? }
    }

    var ids: [ID] { readIDs() ?? [] }

    func readIDs() -> [ID]? {
        var address = address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr,
            size % 4 == 0
        else { return nil }
        if size == 0 { return [] }
        var result = [ID](repeating: 0, count: Int(size / 4))
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &result) == noErr, size % 4 == 0,
            size <= result.count * 4
        else { return nil }
        return Array(result.prefix(Int(size / 4)))
    }
}

public struct Output: Equatable {
    let id: ID
    public let uid: String
    let rate: Double
    public let name: String
    public let volume: Double?
    public let muted: Bool?
    public let canMute: Bool
    public let canAdjust: Bool
    public let kind: OutputKind
    var matchesDefault: Bool {
        Property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice).read(
            AudioObjectID(0)) == id && Property(id, kAudioDevicePropertyDeviceUID).string == uid
    }

    public static func current() -> Output? {
        guard
            let id = Property(
                AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice
            ).read(ID(0)),
            id != 0, let uid = Property(id, kAudioDevicePropertyDeviceUID).string,
            let rate = Property(id, kAudioDevicePropertyNominalSampleRate).read(0.0), rate > 0
        else { return nil }
        let volume = Property(id, kAudioDevicePropertyVolumeScalar, outputScope)
        let mute = Property(id, kAudioDevicePropertyMute, outputScope)
        let transport = Property(id, kAudioDevicePropertyTransportType).read(UInt32(0)) ?? 0
        let name = Property(id, kAudioObjectPropertyName).string ?? "System output"
        return Output(
            id: id, uid: uid, rate: rate,
            name: name,
            volume: volume.read(Float(0)).map(Double.init), muted: mute.read(UInt32(0)).map { $0 != 0 },
            canMute: mute.writable, canAdjust: volume.writable,
            kind: OutputKind(transport: transport, name: name))
    }
    public func set(volume: Double) -> Bool {
        guard matchesDefault, (0...1).contains(volume) else { return false }
        return Property(id, kAudioDevicePropertyVolumeScalar, outputScope).write(Float(volume))
    }
    public func toggleMute() -> Bool {
        guard let device = Self.current(), device.uid == uid, device.id == id, let muted = device.muted else {
            return false
        }
        return Property(id, kAudioDevicePropertyMute, outputScope).write(UInt32(muted ? 0 : 1))
            && Self.current()?.muted == !muted
    }
}

public struct Source: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let url: URL
    public var processes: [AudioObjectID]
    public var routedElsewhere: Bool

    public init(id: String, name: String, url: URL, processes: [AudioObjectID], routedElsewhere: Bool) {
        self.id = id
        self.name = name
        self.url = url
        self.processes = processes
        self.routedElsewhere = routedElsewhere
    }

    public var isInstalled: Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Info.plist").path)
    }

    static func owner(_ executable: URL) -> URL? {
        var path = executable.standardizedFileURL
        var owner: URL?
        while path.pathComponents.count > 1 {
            if path.pathExtension == "app" { owner = path }
            path.deleteLastPathComponent()
        }
        return owner
    }

    private static func executable(_ pid: pid_t) -> URL? {
        if let url = NSRunningApplication(processIdentifier: pid)?.executableURL { return url }
        guard let path = mm_executable(pid) else { return nil }
        defer { free(path) }
        return URL(fileURLWithFileSystemRepresentation: path, isDirectory: false, relativeTo: nil)
    }

    // A failed HAL read is not evidence of a process exiting. Retry rather than
    // dropping a live channel, which would return its original full-volume signal.
    public static func scan(output: Output, previous: [Source]) -> [Source]? {
        let tracked = Set(previous.flatMap(\.processes))
        var grouped = [String: Source]()
        guard
            let list = Property(
                AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList
            )
            .readIDs()
        else { return nil }
        for object in list {
            guard let running = Property(object, kAudioProcessPropertyIsRunningOutput).read(UInt32(0)) else {
                if tracked.contains(object) { return nil }
                continue
            }
            guard running == 1 else { continue }
            guard let pid = Property(object, kAudioProcessPropertyPID).read(pid_t(0)),
                pid > 0, pid != getpid(),
                let executable = executable(pid),
                let url = owner(executable), let bundle = Bundle(url: url),
                let key = bundle.bundleIdentifier, key != Bundle.main.bundleIdentifier
            else {
                if tracked.contains(object) { return nil }
                continue
            }
            guard let devices = Property(object, kAudioProcessPropertyDevices, outputScope).readIDs(),
                !devices.isEmpty
            else {
                if tracked.contains(object) { return nil }
                continue
            }
            let name =
                (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            var source =
                grouped[key] ?? Source(id: key, name: name, url: url, processes: [], routedElsewhere: false)
            if devices.contains(where: { $0 != output.id }) || source.url != url {
                source.routedElsewhere = true
            }
            source.processes.append(object)
            grouped[key] = source
        }
        guard output.matchesDefault else { return nil }
        return grouped.values.map { source in
            var result = source
            result.processes.sort()
            return result
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
