import SwiftUI
import AppKit
import ServiceManagement

@main
struct ClaudeBarLimitApp: App {
    @StateObject private var store = UsageStore(service: ClaudeUsageService(), playAlert: AlertSound.play)
    @StateObject private var login = LaunchAtLogin()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(store: store, login: login)
        } label: {
            MenuBarLabel(store: store)
                .task { store.start() }
        }
    }
}

struct MenuContent: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var login: LaunchAtLogin

    var body: some View {
        let now = Date()
        Text(headerText(now))
        if let report = store.report {
            metricRows(title: "Current session (5h)", report.session, now: now)
            if let weekly = report.weekly {
                metricRows(title: "Weekly (7d)", weekly, now: now)
            }
            ForEach(report.extraWeekly, id: \.label) { m in
                Text("\(m.label.capitalized): \(store.percent(for: m))% \(store.showRemaining ? "remaining" : "used")")
            }
        }
        if let err = store.lastError {
            Divider()
            Text(err.message)
        }
        Divider()
        Button(store.refreshing ? "Refreshing…" : "Refresh now") { store.refreshNow() }
            .keyboardShortcut("r")
            .disabled(store.refreshing)
        Toggle("Show remaining in menu bar", isOn: $store.showRemaining)
        Menu("Alerts") {
            Toggle("Sound alert at 80% and 95%", isOn: $store.soundAlerts)
            Toggle("Color menu bar at 80% and 95%", isOn: $store.colorAlerts)
        }
        Toggle("Open at login", isOn: Binding(get: { login.isEnabled }, set: { login.set($0) }))
        if login.needsApproval {
            Button("Approve in System Settings → Login Items…") { SMAppService.openSystemSettingsLoginItems() }
        }
        if let e = login.lastError { Text(e) }
        Picker("Refresh every", selection: $store.refreshInterval) {
            Text("1 minute").tag(60.0)
            Text("5 minutes").tag(300.0)
            Text("10 minutes").tag(600.0)
        }
        Divider()
        Link("Open Claude billing", destination: URL(string: "https://claude.ai/settings/billing")!)
        Link("Open Claude", destination: URL(string: "https://claude.ai")!)
        Divider()
        Text("Unofficial · not affiliated with Anthropic")
        Button("Quit ClaudeBarLimit") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func headerText(_ now: Date) -> String {
        guard let t = store.lastSuccess else { return store.refreshing ? "ClaudeBarLimit — loading…" : "ClaudeBarLimit — no data yet" }
        let age = Formatting.relativeAge(of: t, now: now)
        return store.isStale(at: now) ? "ClaudeBarLimit — STALE, last updated \(age)" : "ClaudeBarLimit — updated \(age)"
    }

    @ViewBuilder
    private func metricRows(title: String, _ m: UsageMetric, now: Date) -> some View {
        Text("\(title): \(store.percent(for: m))% \(store.showRemaining ? "remaining" : "used")")
        Text("   \(store.showRemaining ? m.percentUsed : m.percentRemaining)% \(store.showRemaining ? "used" : "remaining")")
        if let r = Formatting.resetLine(m, now: now) { Text("   \(r)") }
    }
}

/// Menu bar title. Tinted text has to be drawn into a non-template image: the menu bar renders plain `Text` monochrome.
struct MenuBarLabel: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        let title = store.menuBarTitle()
        Group {
            if let color = Self.color(for: store.titleAlertLevel) {
                Image(nsImage: Self.render(title, color: color))
            } else {
                Text(title)
            }
        }
        .accessibilityLabel(store.accessibilityTitle())
    }

    static func color(for level: AlertLevel) -> NSColor? {
        switch level {
        case .normal: return nil
        case .warning: return NSColor(srgbRed: 0xFC / 255.0, green: 0xD7 / 255.0, blue: 0x57 / 255.0, alpha: 1) // #FCD757
        case .critical: return NSColor(srgbRed: 0xF4 / 255.0, green: 0x66 / 255.0, blue: 0x83 / 255.0, alpha: 1) // #F46683
        }
    }

    static func render(_ text: String, color: NSColor) -> NSImage {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.menuBarFont(ofSize: 0), .foregroundColor: color]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        let image = NSImage(size: NSSize(width: ceil(size.width), height: ceil(size.height)), flipped: false) { rect in
            str.draw(in: rect)
            return true
        }
        image.isTemplate = false
        return image
    }
}

enum AlertSound {
    static func play(_ level: AlertLevel) {
        let name: NSSound.Name = level == .critical ? "Sosumi" : "Glass"
        NSSound(named: name)?.play()
    }
}
