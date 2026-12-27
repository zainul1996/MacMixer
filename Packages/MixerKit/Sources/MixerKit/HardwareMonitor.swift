import CoreAudio
import Foundation

// Core Audio reports the process list and stream activity independently.
// Attach listeners to idle processes too so a saved level follows resumed playback.
public final class HardwareMonitor {
    private struct Key: Hashable {
        let id: AudioObjectID
        let selector: AudioObjectPropertySelector
        let scope: AudioObjectPropertyScope

        init(
            _ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
            _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
        ) {
            self.id = id
            self.selector = selector
            self.scope = scope
        }
        var address: AudioObjectPropertyAddress { Property(id, selector, scope).address }
    }

    private let queue: DispatchQueue
    private var keys = Set<Key>()
    private let listener: AudioObjectPropertyListenerBlock

    public init(queue: DispatchQueue, changed: @escaping () -> Void) {
        self.queue = queue
        listener = { _, _ in DispatchQueue.main.async(execute: changed) }
    }

    public func observe(_ output: Output?) {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var next: Set<Key> = [
            Key(system, kAudioHardwarePropertyDefaultOutputDevice),
            Key(system, kAudioHardwarePropertyProcessObjectList),
            Key(system, kAudioHardwarePropertyDevices),
        ]
        for id in Property(system, kAudioHardwarePropertyProcessObjectList).ids {
            next.insert(Key(id, kAudioProcessPropertyIsRunningOutput))
            next.insert(Key(id, kAudioProcessPropertyDevices, outputScope))
        }
        if let id = output?.id {
            next.insert(Key(id, kAudioDevicePropertyNominalSampleRate))
            next.insert(Key(id, kAudioDevicePropertyMute, outputScope))
            next.insert(Key(id, kAudioDevicePropertyVolumeScalar, outputScope))
        }
        remove(keys.subtracting(next))
        for key in next.subtracting(keys) {
            var address = key.address
            if AudioObjectAddPropertyListenerBlock(key.id, &address, queue, listener) == noErr {
                keys.insert(key)
            }
        }
    }

    private func remove(_ obsolete: Set<Key>) {
        for key in obsolete {
            var address = key.address
            AudioObjectRemovePropertyListenerBlock(key.id, &address, queue, listener)
            keys.remove(key)
        }
    }
    deinit { remove(keys) }
}
