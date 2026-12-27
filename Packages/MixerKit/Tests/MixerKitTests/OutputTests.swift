import CoreAudio
import Render
import XCTest

@testable import MixerKit

final class OutputTests: XCTestCase {
    func testTransportAndProductIcons() {
        let wireless = kAudioDeviceTransportTypeBluetooth
        XCTAssertEqual(OutputKind(transport: wireless, name: "AirPods Pro"), .airPodsPro)
        XCTAssertEqual(OutputKind(transport: wireless, name: "AirPods Max"), .airPodsMax)
        XCTAssertEqual(OutputKind(transport: wireless, name: "Speaker"), .bluetooth)
        XCTAssertEqual(OutputKind(transport: kAudioDeviceTransportTypeBuiltIn, name: "Headphones"), .headphones)
        XCTAssertEqual(OutputKind(transport: kAudioDeviceTransportTypeHDMI, name: "AirPods"), .display)
        XCTAssertEqual(OutputKind(transport: 0, name: ""), .other)
    }

    func testConfirmationRequiresMatchingUID() {
        let change = OutputChange(target: "new", now: 12)
        XCTAssertEqual(change.state(current: nil, now: 13), .switching)
        XCTAssertEqual(change.state(current: "old", now: 17.99), .switching)
        XCTAssertEqual(change.state(current: "new", now: 18), .confirmed)
        XCTAssertEqual(change.state(current: "old", now: 18), .timedOut)
    }

    func testFailedReadIsNotAnEmptyList() {
        XCTAssertNil(Property(kAudioObjectUnknown, kAudioHardwarePropertyDevices).readIDs())
    }

    func testConnectedOutputsReadOnly() throws {
        guard let current = Output.current() else { throw XCTSkip("No system output") }
        let devices = try XCTUnwrap(OutputDevice.available())
        XCTAssertEqual(devices.count, Set(devices.map(\.id)).count)
        XCTAssertTrue(devices.allSatisfy { !$0.id.isEmpty && !$0.name.isEmpty })
        guard current.matchesDefault else { throw XCTSkip("System changed output during enumeration") }
        if Property(current.id, kAudioDevicePropertyIsHidden).read(UInt32(0)) != 1 {
            XCTAssertTrue(devices.contains { $0.id == current.uid && $0.kind == current.kind })
        }
    }

    func testSeparateChannelsAndMonoDownmix() throws {
        let quiet = try XCTUnwrap(mm_create(0.25, 48000))
        let loud = try XCTUnwrap(mm_create(1, 48000))
        defer {
            mm_destroy(quiet)
            mm_destroy(loud)
        }
        func render(_ state: OpaquePointer, channels: Int) -> [Float] {
            var source: [Float] = [0.75, -0.25, 0.5, 1]
            var samples = [Float](repeating: 0, count: 2 * channels)
            source.withUnsafeMutableBytes { input in
                samples.withUnsafeMutableBytes { output in
                    var src = AudioBufferList(
                        mNumberBuffers: 1,
                        mBuffers: AudioBuffer(
                            mNumberChannels: 2, mDataByteSize: UInt32(input.count), mData: input.baseAddress))
                    var dst = AudioBufferList(
                        mNumberBuffers: 1,
                        mBuffers: AudioBuffer(
                            mNumberChannels: UInt32(channels), mDataByteSize: UInt32(output.count),
                            mData: output.baseAddress))
                    var time = AudioTimeStamp()
                    withUnsafePointer(to: &time) { t in
                        XCTAssertEqual(
                            mm_process(0, t, &src, t, &dst, t, UnsafeMutableRawPointer(state)), noErr)
                    }
                }
            }
            return samples
        }
        XCTAssertEqual(render(quiet, channels: 2), [0.1875, -0.0625, 0.125, 0.25])
        XCTAssertEqual(render(loud, channels: 1), [0.25, 0.75])
        XCTAssertEqual(render(loud, channels: 2), [0.75, -0.25, 0.5, 1])
        XCTAssertEqual(mm_callbacks(quiet), 1)
        XCTAssertEqual(mm_callbacks(loud), 2)
    }
}
