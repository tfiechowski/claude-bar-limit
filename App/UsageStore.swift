import Foundation
import Combine

/// How close the current session is to its limit, based on percent used (independent of the used/remaining display).
enum AlertLevel: Int, Comparable {
    case normal = 0, warning, critical

    static let warningThreshold = 80
    static let criticalThreshold = 95

    init(percentUsed: Int) {
        if percentUsed >= Self.criticalThreshold { self = .critical }
        else if percentUsed >= Self.warningThreshold { self = .warning }
        else { self = .normal }
    }

    static func < (a: AlertLevel, b: AlertLevel) -> Bool { a.rawValue < b.rawValue }
}

@MainActor
final class UsageStore: ObservableObject {
    static let allowedIntervals: [TimeInterval] = [60, 300, 600]
    static let maxBackoff: TimeInterval = 600

    @Published private(set) var report: UsageReport?
    @Published private(set) var lastSuccess: Date?
    @Published private(set) var lastError: UsageError?
    @Published private(set) var refreshing = false
    @Published private(set) var consecutiveFailures = 0

    @Published var showRemaining: Bool { didSet { defaults.set(showRemaining, forKey: "showRemaining") } }
    @Published var soundAlerts: Bool { didSet { defaults.set(soundAlerts, forKey: "soundAlerts") } }
    @Published var colorAlerts: Bool { didSet { defaults.set(colorAlerts, forKey: "colorAlerts") } }
    @Published var refreshInterval: TimeInterval {
        didSet { defaults.set(refreshInterval, forKey: "refreshInterval"); if loop != nil { reschedule() } }
    }

    private let service: UsageFetching
    private let defaults: UserDefaults
    private let clock: () -> Date
    private let playAlert: (AlertLevel) -> Void
    private var loop: Task<Void, Never>?
    /// Highest level already announced for the current session; drops back when usage falls (e.g. after a reset).
    private(set) var announcedLevel: AlertLevel = .normal

    init(service: UsageFetching, defaults: UserDefaults = .standard, clock: @escaping () -> Date = { Date() },
         playAlert: @escaping (AlertLevel) -> Void = { _ in }) {
        self.service = service
        self.defaults = defaults
        self.clock = clock
        self.playAlert = playAlert
        self.showRemaining = defaults.bool(forKey: "showRemaining")
        self.soundAlerts = defaults.bool(forKey: "soundAlerts")
        self.colorAlerts = defaults.bool(forKey: "colorAlerts")
        let saved = defaults.double(forKey: "refreshInterval")
        self.refreshInterval = Self.allowedIntervals.contains(saved) ? saved : 60
    }

    deinit { loop?.cancel() }

    // MARK: Scheduling

    func start() {
        guard loop == nil else { return }
        reschedule()
    }

    /// Delay until the next automatic refresh: the user's interval, doubled per consecutive failure, capped.
    var nextDelay: TimeInterval {
        guard consecutiveFailures > 0 else { return refreshInterval }
        let factor = pow(2.0, Double(min(consecutiveFailures, 6)))
        return min(Self.maxBackoff, max(refreshInterval, refreshInterval * factor))
    }

    private func reschedule() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                let delay = self.nextDelay
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
    }

    // MARK: Refresh

    /// Manual and automatic refreshes share this path. Overlapping calls are ignored.
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        let result = await service.fetch()
        switch result {
        case .success(let r):
            report = r
            lastSuccess = clock()
            lastError = nil
            consecutiveFailures = 0
            updateAlert(for: r)
        case .failure(let e):
            lastError = e
            consecutiveFailures += 1
        }
        refreshing = false
    }

    func refreshNow() { Task { await refresh() } }

    /// Plays a sound once when the session crosses 80% and once more at 95%.
    private func updateAlert(for r: UsageReport) {
        let level = AlertLevel(percentUsed: r.session.percentUsed)
        if level > announcedLevel, soundAlerts { playAlert(level) }
        announcedLevel = level
    }

    // MARK: Derived state

    /// Cached data is stale if the latest refresh failed, it is too old, or its reset time has already passed.
    func isStale(at now: Date = Date()) -> Bool {
        guard report != nil, let lastSuccess else { return false }
        if lastError != nil { return true }
        if now.timeIntervalSince(lastSuccess) > max(refreshInterval * 3, 180) { return true }
        if let reset = report?.session.resetDate, reset < now { return true }
        return false
    }

    /// Level used to tint the menu bar title; `.normal` when coloring is off or there is no data.
    var titleAlertLevel: AlertLevel {
        guard colorAlerts, let report else { return .normal }
        return AlertLevel(percentUsed: report.session.percentUsed)
    }

    func percent(for metric: UsageMetric) -> Int { showRemaining ? metric.percentRemaining : metric.percentUsed }

    func menuBarTitle(at now: Date = Date()) -> String {
        guard let report else { return "C: ?%" }
        let base = "C: \(percent(for: report.session))%"
        return isStale(at: now) ? base + " ⚠︎" : base
    }

    func accessibilityTitle(at now: Date = Date()) -> String {
        guard let report else { return "Claude usage unavailable" }
        let p = percent(for: report.session)
        let kind = showRemaining ? "remaining" : "used"
        return "Claude session usage: \(p) percent \(kind)" + (isStale(at: now) ? ", data may be out of date" : "")
    }
}
