import CoreAudio
import Foundation

public enum OutputKind: Equatable {
    case builtIn, headphones, airPods, airPodsPro, airPodsMax, bluetooth, display, airPlay, usb, other

    public var symbol: String {
        switch self {
        case .builtIn: return "laptopcomputer"
        case .headphones: return "headphones"
        case .airPods: return "airpods"
        case .airPodsPro: return "airpodspro"
        case .airPodsMax: return "airpodsmax"
        case .display: return "display"
        case .airPlay: return "airplayaudio"
        case .usb: return "cable.connector"
        case .bluetooth: return "hifispeaker.fill"
        case .other: return "speaker.wave.2.fill"
        }
    }

    init(transport: UInt32, name: String) {
        let name = name.lowercased()
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            if name.contains("airpods max") {
                self = .airPodsMax
            } else if name.contains("airpods pro") {
                self = .airPodsPro
            } else if name.contains("airpods") {
                self = .airPods
            } else if name.contains("headphone") || name.contains("headset") || name.contains("earbuds") {
                self = .headphones
            } else {
                self = .bluetooth
            }
        case kAudioDeviceTransportTypeBuiltIn:
            self = name.contains("headphone") ? .headphones : .builtIn
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: self = .display
        case kAudioDeviceTransportTypeAirPlay: self = .airPlay
        case kAudioDeviceTransportTypeUSB: self = .usb
        default: self = .other
        }
    }
}

public struct OutputDevice: Identifiable, Equatable {
    private let object: AudioObjectID
    public let id: String
    public let name: String
    public let kind: OutputKind
    public let connection: String

    private static func inspect(_ object: AudioObjectID) -> Self? {
        guard Property(object, kAudioDevicePropertyDeviceIsAlive).read(UInt32(0)) == 1,
            Property(object, kAudioDevicePropertyIsHidden).read(UInt32(0)) != 1,
            Property(object, kAudioDevicePropertyDeviceCanBeDefaultDevice, outputScope).read(UInt32(0)) == 1,
            !Property(object, kAudioDevicePropertyStreams, outputScope).ids.isEmpty,
            let uid = Property(object, kAudioDevicePropertyDeviceUID).string, !uid.isEmpty,
            let name = Property(object, kAudioObjectPropertyName).string
        else { return nil }
        let transport = Property(object, kAudioDevicePropertyTransportType).read(UInt32(0)) ?? 0
        let label: String
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: label = "Bluetooth"
        case kAudioDeviceTransportTypeBuiltIn: label = "Built-in"
        case kAudioDeviceTransportTypeHDMI: label = "HDMI"
        case kAudioDeviceTransportTypeDisplayPort: label = "DisplayPort"
        case kAudioDeviceTransportTypeAirPlay: label = "AirPlay"
        case kAudioDeviceTransportTypeUSB: label = "USB"
        default: label = "Audio output"
        }
        return Self(
            object: object, id: uid, name: name, kind: .init(transport: transport, name: name),
            connection: label)
    }

    public static func available() -> [Self]? {
        guard
            let objects = Property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices)
                .readIDs()
        else { return nil }
        return objects.compactMap(inspect).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // Never copy volume or mute across devices. The caller confirms the default by reading it back.
    public func requestSelection() -> Bool {
        guard Self.inspect(object)?.id == id else { return false }
        let property = Property(
            AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
        if property.read(AudioObjectID(0)) == object { return true }
        return property.write(object)
    }
}

public struct OutputChange: Equatable {
    public let target: String
    private let deadline: TimeInterval
    public enum State { case switching, confirmed, timedOut }
    public init(target: String, now: TimeInterval) {
        self.target = target
        deadline = now + 6
    }
    public func state(current: String?, now: TimeInterval) -> State {
        if current == target { return .confirmed }
        return now < deadline ? .switching : .timedOut
    }
}
