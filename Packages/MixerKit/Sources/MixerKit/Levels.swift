import Foundation

public struct Level: Codable, Equatable {
    public var gain: Double = 1
    public var muted = false
    public init() {}
    public mutating func adjust(_ value: Double) {
        gain = min(max(value, 0), 1)
        muted = false
    }
    public mutating func toggle() {
        if gain == 0 {
            gain = 1
            muted = false
        } else {
            muted.toggle()
        }
    }
    public func effective(factor: Double = 1) -> Double {
        muted ? 0 : gain * factor
    }
}

public struct Priority {
    public var selected = Set<String>()
    public private(set) var active = Set<String>()
    private var suppressed = Set<String>()
    private var overrides = Set<String>()
    private var began = [String: TimeInterval]()
    private var ended = [String: TimeInterval]()

    public init() {}
    public mutating func update(streaming: Set<String>, now: TimeInterval) {
        for id in selected.union(active).union(began.keys) {
            if selected.contains(id) && streaming.contains(id) {
                ended[id] = nil
                if began[id] == nil { began[id] = now }
                if now - (began[id] ?? now) >= 2 { active.insert(id) }
            } else {
                began[id] = nil
                if active.contains(id) && selected.contains(id) {
                    if ended[id] == nil { ended[id] = now }
                    if now - (ended[id] ?? now) < 5 { continue }
                }
                ended[id] = nil
                active.remove(id)
                suppressed.remove(id)
            }
        }
        if active.isEmpty { overrides.removeAll() }
    }
    public var triggers: Set<String> { active.subtracting(suppressed) }
    public mutating func undo() { suppressed.formUnion(active) }
    public mutating func override(_ id: String) {
        if !active.isEmpty { overrides.insert(id) }
    }
    public func factor(_ id: String, silence: Bool) -> Double {
        guard !triggers.isEmpty, !selected.contains(id), !overrides.contains(id) else { return 1 }
        return silence ? 0 : 0.2
    }
}

public struct Activity {
    private var last = [String: TimeInterval]()
    public private(set) var recent = [String]()
    public init() {}
    public mutating func update(_ running: [String], now: TimeInterval, pinned: Set<String>) {
        for id in running {
            if last[id] == nil {
                recent.removeAll { $0 == id }
                recent.insert(id, at: 0)
            }
            last[id] = now
        }
        last = last.filter { pinned.contains($0.key) || now - $0.value < 15 }
        recent = Array(recent.prefix(12))
    }
    public mutating func remove(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        recent.removeAll { ids.contains($0) }
        for id in ids { last[id] = nil }
    }
    public var visible: Set<String> { Set(last.keys) }
}
