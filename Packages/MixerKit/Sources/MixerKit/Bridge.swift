import Darwin
import Foundation
import LocalPeer

public enum Capability: String, Codable { case volume, permission, unsupported, conflict }

public struct BrowserTab: Codable, Identifiable {
    public let id: Int
    public let token: UUID
    public let title: String
    public let muted: Bool
    public let audible: Bool
    public let capability: Capability
    public let gain: Double
    public var icon: Data? = nil
}

public struct Snapshot: Codable {
    public let session: UUID
    public let revision: Int
    public let tabs: [BrowserTab]
    public var version: String? = nil

    public func follows(_ previous: Snapshot?) -> Bool {
        guard revision > 0, tabs.count <= 128, Set(tabs.map(\.id)).count == tabs.count,
            tabs.allSatisfy({
                $0.id >= 0 && $0.title.utf16.count <= 140 && (0...1).contains($0.gain)
                    && ($0.icon == nil || $0.icon?.count == 4096)
            })
        else { return false }
        guard let previous else { return true }
        return session == previous.session && revision > previous.revision
    }
}

public struct Command: Codable {
    public enum Action: String, Codable { case gain, mute, focus, enable }
    public let session: UUID
    public let id: Int
    public let token: UUID
    public let action: Action
    public let gain: Double?
    public let muted: Bool?

    public init(_ action: Action, session: UUID, tab: BrowserTab, gain: Double? = nil) {
        self.action = action
        self.session = session
        id = tab.id
        token = tab.token
        self.gain = gain
        muted = action == .mute ? !tab.muted : nil
    }
}

public enum Framing {
    static let limit = 256 * 1024

    private static func readExactly(_ fd: Int32, _ size: Int) -> Data? {
        var data = Data(count: size)
        let complete = data.withUnsafeMutableBytes { bytes -> Bool in
            var offset = 0
            while offset < size {
                let n = Darwin.read(fd, bytes.baseAddress! + offset, size - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                offset += n
            }
            return true
        }
        return complete ? data : nil
    }

    public static func read<T: Decodable>(_ type: T.Type, from fd: Int32) -> T? {
        guard let header = readExactly(fd, 4) else { return nil }
        let size = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian)
        guard (1...limit).contains(size), let data = readExactly(fd, size) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    public static func write<T: Encodable>(_ message: T, to fd: Int32) -> Bool {
        guard let body = try? JSONEncoder().encode(message), body.count <= limit else { return false }
        var size = UInt32(body.count).littleEndian
        var packet = withUnsafeBytes(of: &size) { Data($0) }
        packet.append(body)
        return packet.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let n = Darwin.write(fd, bytes.baseAddress! + offset, bytes.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                offset += n
            }
            return true
        }
    }
}

public enum ChromeHost {
    public static let origin = "chrome-extension://cabgahpdldodelonopbfkmjdnmijjecg/"
    private static let name = "org.macmixer.bridge"
    static var socketPath: String {
        FileManager.default.temporaryDirectory.appendingPathComponent("org.macmixer.sock").path
    }
    public static func installed(executable: String) -> Bool {
        guard let data = try? Data(contentsOf: registration),
            let config = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return config["path"] as? String == executable && config["allowed_origins"] as? [String] == [origin]
    }
    public static var registration: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support/Google/Chrome/NativeMessagingHosts/\(name).json")
    }
    public static func install(executable: String) throws {
        try install(executable: executable, at: registration)
    }

    static func install(executable: String, at registration: URL) throws {
        let config: [String: Any] = [
            "name": name, "description": "MacMixer",
            "path": executable, "type": "stdio", "allowed_origins": [origin],
        ]
        let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(
            at: registration.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try data.write(to: registration, options: .atomic)
    }

    public static func uninstall() throws {
        try uninstall(at: registration)
    }

    static func uninstall(at url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let data = try Data(contentsOf: url)
        guard let config = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            config["name"] as? String == name,
            config["allowed_origins"] as? [String] == [origin]
        else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.removeItem(at: url)
    }

    public static func relay(appPath: String) {
        let fd = mm_connect(socketPath)
        guard fd >= 0, mm_verify(fd, appPath) else { return }
        signal(SIGPIPE, SIG_IGN)
        DispatchQueue.global().async {
            while let command = Framing.read(Command.self, from: fd) {
                if !Framing.write(command, to: STDOUT_FILENO) { break }
            }
            exit(0)
        }
        var last: Snapshot?
        while let next = Framing.read(Snapshot.self, from: STDIN_FILENO),
            next.follows(last), Framing.write(next, to: fd)
        { last = next }
    }
}

public final class Bridge {
    private let writes = DispatchQueue(label: "org.macmixer.commands")
    private var clients: [UUID: Int32] = [:]
    private let listener: Int32

    private let socketPath: String

    public convenience init?(helper: String, receive: @escaping (UUID, Snapshot?) -> Void) {
        self.init(helper: helper, socketPath: ChromeHost.socketPath, receive: receive)
    }

    init?(helper: String, socketPath: String, receive: @escaping (UUID, Snapshot?) -> Void) {
        self.socketPath = socketPath
        let socket = mm_listen(socketPath)
        guard socket >= 0 else { return nil }
        listener = socket
        DispatchQueue.global(qos: .utility).async { [weak self] in
            while true {
                let peer = accept(socket, nil, nil)
                if peer < 0 && errno == EINTR { continue }
                guard peer >= 0 else { break }
                guard mm_verify(peer, helper) else {
                    close(peer)
                    continue
                }
                let key = UUID()
                self?.writes.sync { self?.clients[key] = peer }
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    var last: Snapshot?
                    while let next = Framing.read(Snapshot.self, from: peer), next.follows(last) {
                        last = next
                        DispatchQueue.main.async { receive(key, next) }
                    }
                    self?.writes.sync { self?.clients[key] = nil }
                    close(peer)
                    DispatchQueue.main.async { receive(key, nil) }
                }
            }
        }
    }

    public func send(_ command: Command, to key: UUID) {
        writes.async { [self] in
            guard let fd = clients[key] else { return }
            if !Framing.write(command, to: fd) { shutdown(fd, SHUT_RDWR) }
        }
    }

    deinit {
        shutdown(listener, SHUT_RDWR)
        close(listener)
        for client in clients.values { shutdown(client, SHUT_RDWR) }
        unlink(socketPath)
    }
}
