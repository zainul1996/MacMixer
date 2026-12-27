import AppKit
import MixerKit
import Observation
import ServiceManagement

struct TabRow: Identifiable {
    let connection: UUID
    let session: UUID
    let tab: BrowserTab
    let canEnable: Bool
    var id: UUID { tab.token }
}

@Observable final class Mixer {
    private(set) var output: Output?
    private(set) var outputs: [OutputDevice]?
    private(set) var pendingOutput: OutputChange?
    private(set) var verifyingRoute = false
    private(set) var solo: String?
    var pickingOutput = false
    private var scanFailures = 0
    private(set) var rows: [Source] = []
    private(set) var recent: [Source] = []
    private(set) var levels: [String: Level]
    private(set) var controls = [String: Control]()
    private(set) var priority = Priority()
    private(set) var tabs: [TabRow] = []
    private(set) var connected = false
    private(set) var needsReload = false
    private(set) var enabled = UserDefaults.standard.bool(forKey: "mixing")
    var showSetup: () -> Void = {}
    var settings = false
    var expanded = true
    var interaction: String?
    var notice: String?
    var silence = UserDefaults.standard.bool(forKey: "silence") {
        didSet {
            UserDefaults.standard.set(silence, forKey: "silence")
            apply()
        }
    }
    var atLogin = SMAppService.mainApp.status == .enabled
    var installed = ChromeHost.installed(executable: Mixer.helper)
    private let queue = DispatchQueue(label: "org.macmixer.control", qos: .userInitiated)
    private let engine = AudioEngine()
    private var bridge: Bridge?
    private var timer: Timer?
    private var monitor: HardwareMonitor?
    private var scanRequested = false
    private var scanning = false
    private var sleeping = false
    private var live: [Source] = []
    private var known = [String: Source]()
    private var activity = Activity()
    private var connections = [UUID: Snapshot]()
    private var pendingSave: DispatchWorkItem?
    private var sequence = 0
    static let chrome = "com.google.Chrome"
    static var helper: String {
        Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("MacMixerHost").path
    }

    init() {
        levels =
            (try? JSONDecoder().decode(
                [String: Level].self,
                from: UserDefaults.standard.data(forKey: "levels") ?? Data())) ?? [:]
        priority.selected = Set(UserDefaults.standard.stringArray(forKey: "priority") ?? [])
    }

    func start() {
        monitor = HardwareMonitor(queue: queue) { [weak self] in self?.refresh() }
        bridge = Bridge(helper: Self.helper) { [weak self] key, snapshot in
            self?.receive(key, snapshot)
        }
        if bridge == nil { notice = "Chrome bridge unavailable. Check for another copy of MacMixer." }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 0.1
    }

    func stop() {
        timer?.invalidate()
        monitor = nil
        bridge = nil
        save()
        suspend()
    }

    func suspend() {
        sleeping = true
        sequence += 1
        queue.sync { engine.stop() }
        controls.removeAll()
    }

    func wake() {
        sleeping = false
        refresh()
    }

    func refresh() {
        guard !sleeping else { return }
        if scanning {
            scanRequested = true
            return
        }
        scanning = true
        queue.async { [weak self, monitor, known, live, pickingOutput] in
            let device = Output.current()
            monitor?.observe(device)
            let devices = pickingOutput ? OutputDevice.available() : nil
            let snapshot = device.flatMap { Source.scan(output: $0, previous: live) }
            let sources = snapshot ?? live
            // Check the bundle itself. Launch Services can retain an uninstalled app's URL.
            let unavailable = Set(known.values.filter { !$0.isInstalled }.map(\.id))
                .subtracting(sources.map(\.id))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scanning = false
                guard !self.sleeping else { return }
                if let devices, self.outputs != devices { self.outputs = devices }
                self.confirmOutput(device)
                if self.scanRequested {
                    self.scanRequested = false
                    self.refresh()
                }
                guard snapshot != nil else {
                    if let device, self.output?.uid != device.uid {
                        self.output = device
                        self.queue.async { [engine = self.engine] in engine.stop() }
                    }
                    self.scanFailures += 1
                    self.verifyingRoute = true
                    self.sequence += 1
                    self.controls.removeAll()
                    if self.scanFailures <= 3 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.refresh()
                        }
                    } else if self.scanFailures == 4 {
                        self.notice = "Audio route unavailable. Retrying…"
                        if device == nil {
                            self.output = nil
                            self.queue.async { [engine = self.engine] in engine.stop() }
                        }
                    }
                    return
                }
                if self.scanFailures >= 4 && self.notice == "Audio route unavailable. Retrying…" {
                    self.notice = nil
                }
                self.scanFailures = 0
                self.verifyingRoute = false
                if self.output?.uid != device?.uid {
                    self.controls.removeAll()
                    if self.interaction == "output" { self.interaction = nil }
                }
                if self.output != device { self.output = device }
                self.activity.remove(unavailable)
                for id in unavailable { self.known[id] = nil }
                self.live = sources
                self.reconcile()
            }
        }
    }

    private func reconcile() {
        let now = ProcessInfo.processInfo.systemUptime
        let ids = live.map(\.id)
        for source in live { known[source.id] = source }
        if let solo, !ids.contains(solo) { self.solo = nil }
        let held = Set(levels.compactMap { $0.value.effective() == 0 ? $0.key : nil })
            .union([interaction].compactMap { $0 })
        activity.update(ids, now: now, pinned: held)
        priority.update(streaming: Set(ids), now: now)
        var visible = activity.visible
        if !tabs.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.chrome) {
            if known[Self.chrome] == nil {
                known[Self.chrome] = Source(
                    id: Self.chrome, name: "Google Chrome", url: url,
                    processes: [], routedElsewhere: false)
            }
            visible.insert(Self.chrome)
        }
        if interaction == nil {
            let order = rows.map(\.id).filter { visible.contains($0) }
            let added = visible.subtracting(order).sorted { (known[$0]?.name ?? $0) < (known[$1]?.name ?? $1) }
            let updated = (order + added).compactMap { known[$0] }
            if updated != rows { rows = updated }
            let history = activity.recent.filter { !visible.contains($0) }.compactMap { known[$0] }
            if history != recent { recent = history }
            known = known.filter { visible.contains($0.key) || activity.recent.contains($0.key) }
        }
        apply()
    }

    private func receive(_ key: UUID, _ snapshot: Snapshot?) {
        connections[key] = snapshot
        connected = !connections.isEmpty
        needsReload = connections.values.contains { $0.version == nil }
        let next = connections.flatMap { connection, value in
            value.tabs.map {
                TabRow(connection: connection, session: value.session, tab: $0, canEnable: value.version != nil)
            }
        }
        let prior = tabs.map(\.id)
        tabs = next.sorted {
            (prior.firstIndex(of: $0.id) ?? Int.max) < (prior.firstIndex(of: $1.id) ?? Int.max)
        }
        reconcile()
    }

    func send(_ action: Command.Action, row: TabRow, gain: Double? = nil) {
        bridge?.send(Command(action, session: row.session, tab: row.tab, gain: gain), to: row.connection)
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        if !value {
            solo = nil
            queue.async { [engine] in engine.stop() }
        }
        UserDefaults.standard.set(value, forKey: "mixing")
        apply()
    }

    func factor(_ id: String) -> Double {
        guard enabled else { return 1 }
        if let solo { return id == solo ? 1 : 0 }
        return priority.factor(id, silence: silence)
    }

    func toggleSolo(_ id: String) {
        solo = solo == id ? nil : id
        apply()
    }
    func label(_ id: String) -> String { known[id]?.name ?? id }
    func isLive(_ id: String) -> Bool { live.contains { $0.id == id } }

    func change(_ id: String, gain: Double? = nil) {
        if let solo, solo != id { self.solo = nil }
        var level = levels[id] ?? Level()
        if let gain { level.adjust(gain) } else { level.toggle() }
        levels[id] = level
        priority.override(id)
        pendingSave?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: task)
        apply()
    }

    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(levels), forKey: "levels") }

    func togglePriority(_ id: String) {
        if !priority.selected.insert(id).inserted { priority.selected.remove(id) }
        UserDefaults.standard.set(Array(priority.selected), forKey: "priority")
        reconcile()
    }

    func undo() {
        priority.undo()
        apply()
    }

    func retry(_ id: String) {
        queue.async { [engine] in engine.retry(id) }
        apply()
    }

    private func apply() {
        guard !sleeping, !verifyingRoute else { return }
        let gains = Dictionary(
            uniqueKeysWithValues: live.map {
                ($0.id, enabled ? (levels[$0.id] ?? Level()).effective(factor: factor($0.id)) : 1.0)
            })
        sequence += 1
        let version = sequence
        queue.async { [weak self, engine, live, output] in
            let result = engine.apply(sources: live, output: output, gains: gains)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.sequence == version else { return }
                if self.controls != result { self.controls = result }
            }
        }
    }

    func select(_ device: OutputDevice) {
        guard pendingOutput == nil else { return }
        if output?.uid == device.id {
            pickingOutput = false
            return
        }
        let change = OutputChange(target: device.id, now: ProcessInfo.processInfo.systemUptime)
        pendingOutput = change
        notice = nil
        queue.async { [weak self] in
            let accepted = device.requestSelection()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.pendingOutput == change else { return }
                if !accepted {
                    self.pendingOutput = nil
                    self.notice = "That output is unavailable. Check its connection and try again."
                }
                self.refresh()
            }
        }
    }

    private func confirmOutput(_ device: Output?) {
        guard let pendingOutput else { return }
        switch pendingOutput.state(current: device?.uid, now: ProcessInfo.processInfo.systemUptime) {
        case .confirmed:
            self.pendingOutput = nil
            pickingOutput = false
        case .switching: break
        case .timedOut:
            self.pendingOutput = nil
            notice = "macOS didn’t confirm the switch. Check Sound settings."
        }
    }

    func setOutput(_ device: Output, volume value: Double? = nil) {
        guard pendingOutput == nil, device.uid == output?.uid else { return }
        queue.async { [weak self] in
            let success = value.map { device.set(volume: $0) } ?? device.toggleMute()
            let updated = Output.current()
            DispatchQueue.main.async { [weak self] in
                if updated?.uid == device.uid { self?.output = updated }
                if !success { self?.notice = "The output device didn’t accept that change." }
            }
        }
    }

    func checkRegistration() {
        installed = ChromeHost.installed(executable: Self.helper)
    }

    func setRegistration(_ add: Bool) {
        do {
            if add { try ChromeHost.install(executable: Self.helper) } else { try ChromeHost.uninstall() }
            checkRegistration()
        } catch { notice = "Couldn’t update Chrome’s helper registration." }
    }

    func setLogin(_ value: Bool) {
        do {
            if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { notice = "Check Login Items in System Settings." }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}
