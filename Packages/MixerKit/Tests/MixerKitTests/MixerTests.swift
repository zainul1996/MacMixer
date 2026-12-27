import CoreAudio
import LocalPeer
import Render
import XCTest

@testable import MixerKit

final class MixerTests: XCTestCase {
    func testCompositionAndMute() {
        var level = Level()
        level.adjust(0.5)
        XCTAssertEqual(level.effective() * 0.4, 0.2)
        level.toggle()
        XCTAssertEqual(level.effective(), 0)
        level.toggle()
        XCTAssertEqual(level.effective(factor: 0.2), 0.1)
        level.adjust(1.5)
        XCTAssertEqual(level.gain, 1)
    }

    func testPriorityOverlapNewAppsAndUndo() {
        var policy = Priority()
        policy.selected = ["a", "b"]
        policy.update(streaming: ["a"], now: 0)
        XCTAssertEqual(policy.factor("c", silence: true), 1)
        policy.update(streaming: ["a", "b"], now: 2)
        policy.update(streaming: ["a", "b"], now: 4)
        XCTAssertEqual(policy.triggers, ["a", "b"])
        XCTAssertEqual(policy.factor("b", silence: true), 1)
        XCTAssertEqual(policy.factor("new", silence: false), 0.2)
        policy.override("c")
        XCTAssertEqual(policy.factor("c", silence: true), 1)
        policy.update(streaming: ["b"], now: 5)
        policy.update(streaming: ["b"], now: 10)
        XCTAssertEqual(policy.triggers, ["b"])
        policy.undo()
        policy.update(streaming: ["b"], now: 12)
        XCTAssertEqual(policy.factor("new", silence: true), 1)
        policy.update(streaming: [], now: 13)
        policy.update(streaming: [], now: 18)
        policy.update(streaming: ["a"], now: 19)
        policy.update(streaming: ["a"], now: 21)
        XCTAssertEqual(policy.factor("c", silence: true), 0)
    }

    func testActivityAndExpiry() {
        var activity = Activity()
        activity.update(["active", "muted"], now: 1, pinned: [])
        activity.update([], now: 15.9, pinned: [])
        XCTAssertEqual(activity.visible.count, 2)
        activity.update([], now: 16, pinned: ["muted"])
        XCTAssertEqual(activity.visible, ["muted"])
        XCTAssertEqual(activity.recent.count, 2)
    }

    func testHelperOwnership() {
        let url = URL(
            fileURLWithPath: "/Applications/Parent.app/Contents/Frameworks/Child.app/Contents/MacOS/Child")
        XCTAssertEqual(Source.owner(url)?.lastPathComponent, "Parent.app")
        XCTAssertNil(Source.owner(URL(fileURLWithPath: "/usr/bin/unknown")))
    }

    func testWireValidation() throws {
        let session = UUID()
        let previous = Snapshot(session: session, revision: 1, tabs: [])
        XCTAssertFalse(previous.follows(previous))
        XCTAssertFalse(Snapshot(session: UUID(), revision: 2, tabs: []).follows(previous))
        XCTAssertTrue(Snapshot(session: session, revision: 2, tabs: []).follows(previous))
        let pipe = Pipe()
        let fd = pipe.fileHandleForReading.fileDescriptor
        XCTAssertTrue(Framing.write(previous, to: pipe.fileHandleForWriting.fileDescriptor))
        XCTAssertEqual(Framing.read(Snapshot.self, from: fd)?.session, session)
        try pipe.fileHandleForWriting.write(contentsOf: Data([255, 255, 255, 255]))
        XCTAssertNil(Framing.read(Snapshot.self, from: fd))
    }

    func testHostInstallAndRemoval() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("org.macmixer.bridge.json")
        try ChromeHost.install(executable: "/Applications/MacMixer.app/Contents/MacOS/MacMixerHost", at: url)
        let data = try Data(contentsOf: url)
        let config = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(config["allowed_origins"] as? [String], [ChromeHost.origin])
        try ChromeHost.uninstall(at: url)
        try ChromeHost.uninstall(at: url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        try Data("{}".utf8).write(to: url)
        XCTAssertThrowsError(try ChromeHost.uninstall(at: url))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testAuthenticatedRoundTrip() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        let executable = try XCTUnwrap(mm_executable(getpid()))
        defer { free(executable) }
        let received = expectation(description: "A validated snapshot reaches the main queue")
        var connection: UUID?
        let bridge = try XCTUnwrap(
            Bridge(helper: String(cString: executable), socketPath: path) { key, snapshot in
                if snapshot != nil {
                    connection = key
                    received.fulfill()
                }
            })
        let fd = mm_connect(path)
        defer { close(fd) }
        XCTAssertGreaterThanOrEqual(fd, 0)
        guard mm_verify(fd, executable) else { return XCTFail("Peer identity mismatch") }
        let tab = BrowserTab(
            id: 1, token: UUID(), title: "Test", muted: false,
            audible: true, capability: .volume, gain: 1)
        let snapshot = Snapshot(session: UUID(), revision: 1, tabs: [tab])
        XCTAssertTrue(Framing.write(snapshot, to: fd))
        wait(for: [received], timeout: 2)
        let command = Command(.gain, session: snapshot.session, tab: tab, gain: 0.35)
        bridge.send(command, to: try XCTUnwrap(connection))
        var pollFD = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard poll(&pollFD, 1, 2000) == 1 else { return XCTFail("No reply") }
        let reply = try XCTUnwrap(Framing.read(Command.self, from: fd))
        XCTAssertEqual(reply.token, tab.token)
        XCTAssertEqual(reply.session, snapshot.session)
        XCTAssertEqual(reply.gain, 0.35)
        withExtendedLifetime(bridge) {}
    }

    func testUntrustedPeerRejected() {
        var pair = [Int32](repeating: 0, count: 2)
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
        defer { for fd in pair { close(fd) } }
        XCTAssertFalse(mm_verify(pair[0], "/bin/ls"))
    }

    func testMissingOutput() {
        let source = Source(
            id: "app", name: "App", url: URL(fileURLWithPath: "/"), processes: [], routedElsewhere: false)
        XCTAssertEqual(
            AudioEngine().apply(sources: [source], output: nil, gains: [:])["app"],
            .unavailable("No output device"))
    }

    func testRenderGainAndRamp() throws {
        let state = try XCTUnwrap(mm_create(0.5, 48000))
        defer { mm_destroy(state) }
        var signal = [Float](repeating: 1, count: 1024)
        var result = [Float](repeating: 0, count: 1024)
        signal.withUnsafeMutableBytes { input in
            result.withUnsafeMutableBytes { output in
                var src = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 2,
                        mDataByteSize: UInt32(input.count), mData: input.baseAddress))
                var dst = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 2,
                        mDataByteSize: UInt32(output.count), mData: output.baseAddress))
                let time = UnsafeMutablePointer<AudioTimeStamp>.allocate(capacity: 1)
                time.initialize(to: AudioTimeStamp())
                defer { time.deallocate() }
                mm_gain(state, 0)
                XCTAssertEqual(
                    mm_process(0, time, &src, time, &dst, time, UnsafeMutableRawPointer(state)), noErr)
            }
        }
        XCTAssertEqual(result[0], result[1])
        XCTAssertEqual(result[0], 0.5, accuracy: 0.01)
        XCTAssertEqual(result.last, 0)
        XCTAssertEqual(mm_peak(state), 1)
        XCTAssertFalse(mm_failed(state))
    }
}
