import Foundation

// Minimal dependency-free test harness (works with just the Command Line Tools).
nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var checks = 0
func check(_ cond: @autoclosure () async -> Bool, _ msg: String, line: Int = #line) async {
    checks += 1
    if !(await cond()) { failures += 1; print("  FAIL (line \(line)): \(msg)") }
}
func test(_ name: String, _ body: () async throws -> Void) async {
    print("• \(name)")
    do { try await body() } catch { failures += 1; print("  FAIL: threw \(error)") }
}
func fixture(_ n: String) -> String {
    let dir = URL(fileURLWithPath: CommandLine.arguments[1])
    return try! String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8)
}

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "Europe/Warsaw")!
let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: 23, minute: 30))!

await test("parser: full real-world output") {
    let r = try UsageParser.parse(fixture("usage_full.txt"), now: now)
    await check(r.session.percentUsed == 36, "session 36")
    await check(r.session.percentRemaining == 64, "remaining 64")
    await check(r.weekly?.percentUsed == 30, "weekly 30")
    await check(r.extraWeekly.count == 1 && r.extraWeekly[0].percentUsed == 0, "extra model week")
    let expected = cal.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 2, minute: 10))!
    await check(r.session.resetDate == expected, "session reset date \(String(describing: r.session.resetDate))")
    await check(r.session.resetText == "Nov 15 at 2:10am (Europe/Warsaw)", "reset text preserved")
    let wk = cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 11))!
    await check(r.weekly?.resetDate == wk, "weekly reset date")
}
await test("parser: ANSI + time-only reset") {
    let r = try UsageParser.parse(fixture("usage_ansi_timeonly.txt"), now: now)
    await check(r.session.percentUsed == 81, "81")
    let expected = cal.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 2))!
    await check(r.session.resetDate == expected, "next 2am")
    await check(r.weekly == nil, "no weekly")
}
await test("parser: newer output with progress segments before reset") {
    let dec = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 13, minute: 42))!
    let r = try UsageParser.parse(fixture("usage_with_progress.txt"), now: dec)
    await check(r.session.percentUsed == 11, "session 11")
    await check(r.session.resetText == "Dec 12 at 6pm (Europe/Warsaw)", "session reset text \(String(describing: r.session.resetText))")
    await check(r.session.resetDate == cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 18)), "session reset date")
    await check(r.weekly?.percentUsed == 4, "weekly 4")
    await check(r.weekly?.resetText == "Dec 18 at 11am (Europe/Warsaw)", "weekly reset text")
    await check(r.extraWeekly.isEmpty, "no extra weekly")
    let r2 = try UsageParser.parse("Current session: 10% used · 1h of 5h", now: now)
    await check(r2.session.percentUsed == 10 && r2.session.resetText == nil, "progress without reset")
    let r3 = try UsageParser.parse("Current session: 10% used · resets 2am (America/Port-au-Prince)", now: now)
    await check(r3.session.resetText == "2am (America/Port-au-Prince)", "hyphenated tz kept")
}
await test("parser: missing reset, no weekly") {
    let r = try UsageParser.parse(fixture("usage_no_reset.txt"), now: now)
    await check(r.session.percentUsed == 5 && r.session.resetText == nil && r.session.resetDate == nil, "no reset")
}
await test("parser: year rollover and unparseable reset keep original text") {
    let dec = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 12))!
    let r = try UsageParser.parse("Current session: 10% used · resets Jan 2 at 1am (Europe/Warsaw)", now: dec)
    await check(r.session.resetDate == cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 1)), "next year")
    let r2 = try UsageParser.parse("Current session: 10% used · resets tomorrow-ish", now: now)
    await check(r2.session.resetDate == nil && r2.session.resetText == "tomorrow-ish", "raw text kept")
    let r3 = try UsageParser.parse("Current session: 10% used · resets 2am (Nowhere/Land)", now: now)
    await check(r3.session.resetDate == nil, "bad tz -> no date")
}
await test("parser: clamps and errors") {
    let r = try UsageParser.parse("Current session: 140% used", now: now)
    await check(r.session.percentUsed == 100, "clamped")
    do { _ = try UsageParser.parse(fixture("changed_format.txt"), now: now); await check(false, "should throw") }
    catch { await check((error as? UsageParseError) == .noUsageData, "noUsageData") }
    do { _ = try UsageParser.parse("Current session: lots used", now: now); await check(false, "should throw") }
    catch { await check((error as? UsageParseError) == .unexpectedFormat, "unexpectedFormat") }
}

/// Wraps text in a `--output-format json` result envelope, like the CLI does.
func envelope(_ text: String, isError: Bool = false, subtype: String = "success", localCommand: String? = "usage") -> String {
    var obj: [String: Any] = ["type": "result", "subtype": subtype, "is_error": isError, "result": text]
    if let localCommand { obj["local_command"] = localCommand }
    return String(decoding: try! JSONSerialization.data(withJSONObject: obj), as: UTF8.self)
}

await test("service: error classification") {
    func run(_ out: String, status: Int32? = 0, timedOut: Bool = false) -> Result<UsageReport, UsageError> {
        ClaudeUsageService.interpret(ProcessResult(status: status, output: out, timedOut: timedOut, truncated: false, launchError: nil), now: now)
    }
    if case .success(let r) = run(fixture("usage_json.json")) {
        await check(r.session.percentUsed == 12 && r.weekly?.percentUsed == 5, "real envelope parsed")
        await check(r.session.resetText == "Dec 12 at 6pm (Europe/Warsaw)", "reset text from envelope")
    } else { await check(false, "success expected") }
    if case .success = run("Warning: something\n" + envelope(fixture("usage_full.txt")) + "\n") {} else { await check(false, "envelope among other lines") }
    // Plain text is never parsed for usage, even if it looks right.
    await check(run(fixture("usage_full.txt")) == .failure(.unexpectedFormat), "plain text rejected")
    await check(run(fixture("not_logged_in.txt"), status: 1) == .failure(.notAuthenticated), "auth, no envelope")
    await check(run(envelope("Not logged in · Please run /login", isError: true), status: 1) == .failure(.notAuthenticated), "auth in envelope")
    await check(run(envelope("boom", isError: true, subtype: "error_during_execution"), status: 1) == .failure(.processFailed(status: 1)), "envelope error")
    await check(run("", timedOut: true) == .failure(.timedOut), "timeout")
    await check(run("getaddrinfo ENOTFOUND api.anthropic.com", status: 1) == .failure(.offline), "offline")
    await check(run("boom", status: 7) == .failure(.processFailed(status: 7)), "nonzero")
    await check(run(envelope(fixture("changed_format.txt"))) == .failure(.unexpectedFormat), "format")
    await check(run(fixture("no_subscription_json.json")) == .failure(.noSubscriptionData), "cost stats only -> no subscription")
    await check(run(envelope(fixture("usage_full.txt"), localCommand: "other")) == .failure(.unexpectedFormat), "not the usage command")
    await check(run("error: unknown option '--output-format'", status: 1) == .failure(.cliOutdated), "cli too old for json")
}
await test("service: drops flags an older CLI rejects") {
    final class OldCLI: ProcessRunning, @unchecked Sendable {
        let known: Set<String>
        var calls: [[String]] = []
        init(known: Set<String>) { self.known = known }
        func run(executable: URL, arguments: [String], environment: [String: String],
                 workingDirectory: URL, timeout: TimeInterval, maxOutputBytes: Int) async -> ProcessResult {
            calls.append(arguments)
            if let bad = arguments.first(where: { $0.hasPrefix("--") && !known.contains($0) }) {
                return ProcessResult(status: 1, output: "error: unknown option '\(bad)'", timedOut: false, truncated: false, launchError: nil)
            }
            return ProcessResult(status: 0, output: envelope("Current session: 5% used"), timedOut: false, truncated: false, launchError: nil)
        }
    }
    func fetch(_ cli: OldCLI) async -> Result<UsageReport, UsageError> {
        await ClaudeUsageService(runner: cli, locate: { URL(fileURLWithPath: "/bin/claude") }, now: { now }).fetch()
    }
    let json = ["--output-format", "json"]
    let modern = OldCLI(known: ["--output-format", "--safe-mode", "--no-session-persistence"])
    if case .success = await fetch(modern) {} else { await check(false, "modern success") }
    await check(modern.calls == [["-p"] + json + ["--safe-mode", "--no-session-persistence", "/usage"]], "modern: one call, all flags")
    let mid = OldCLI(known: ["--output-format", "--no-session-persistence"])
    if case .success = await fetch(mid) {} else { await check(false, "mid success") }
    await check(mid.calls.last == ["-p"] + json + ["--no-session-persistence", "/usage"] && mid.calls.count == 2, "mid: drops safe-mode only")
    let ancient = OldCLI(known: ["--output-format"])
    if case .success = await fetch(ancient) {} else { await check(false, "ancient success") }
    await check(ancient.calls.last == ["-p"] + json + ["/usage"] && ancient.calls.count == 3, "ancient: json is never dropped")
    let noJSON = OldCLI(known: [])
    await check(await fetch(noJSON) == .failure(.cliOutdated), "no json support -> outdated")
}
await test("locator: discovery order, symlinks, custom path last") {
    let found = ClaudeLocator.find(home: "/h", pathEnv: "/x", customPath: "/custom/claude", isExecutable: { $0 == "/opt/homebrew/bin/claude" })
    await check(found?.path == "/opt/homebrew/bin/claude", "auto beats custom")
    let c = ClaudeLocator.find(home: "/h", pathEnv: "", customPath: "/custom/claude", isExecutable: { $0 == "/custom/claude" })
    await check(c?.path == "/custom/claude", "custom fallback")
    await check(ClaudeLocator.find(home: "/h", pathEnv: "", customPath: nil, isExecutable: { _ in false }) == nil, "none")
}

await test("runner: success, timeout, huge output, missing binary") {
    let r = SystemProcessRunner()
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let ok = await r.run(executable: URL(fileURLWithPath: "/bin/echo"), arguments: ["hi"], environment: [:], workingDirectory: home, timeout: 5, maxOutputBytes: 1000)
    await check(ok.status == 0 && ok.output == "hi\n" && !ok.timedOut, "echo")
    let t0 = Date()
    let to = await r.run(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["30"], environment: [:], workingDirectory: home, timeout: 0.5, maxOutputBytes: 1000)
    await check(to.timedOut && Date().timeIntervalSince(t0) < 5, "timeout kills child quickly")
    let big = await r.run(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "yes | head -c 5000000"], environment: [:], workingDirectory: home, timeout: 10, maxOutputBytes: 4096)
    await check(big.status == 0 && big.output.utf8.count == 4096 && big.truncated, "cap, no deadlock")
    let miss = await r.run(executable: URL(fileURLWithPath: "/nonexistent/claude"), arguments: [], environment: [:], workingDirectory: home, timeout: 2, maxOutputBytes: 10)
    await check(miss.launchError != nil, "launch error")
}

// Store tests
actor Script: UsageFetching {
    var results: [Result<UsageReport, UsageError>]
    var calls = 0
    var delay: UInt64 = 0
    init(_ r: [Result<UsageReport, UsageError>], delay: UInt64 = 0) { results = r; self.delay = delay }
    func fetch() async -> Result<UsageReport, UsageError> {
        calls += 1
        if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
        return results.count > 1 ? results.removeFirst() : results[0]
    }
    func callCount() -> Int { calls }
}
let sample = UsageReport(session: UsageMetric(label: "session", percentUsed: 19, resetText: nil, resetDate: nil), weekly: nil, extraWeekly: [])

await test("store: title modes, stale marking, backoff") {
    let d = UserDefaults(suiteName: "claudebarlimit.tests.\(UUID())")!
    let svc = Script([.success(sample), .failure(.timedOut)])
    let store = await UsageStore(service: svc, defaults: d, clock: { now })
    await check(store.menuBarTitle(at: now) == "C: ?%", "unavailable")
    await store.refresh()
    await check(store.menuBarTitle(at: now) == "C: 19%", "used")
    await MainActor.run { store.showRemaining = true }
    await check(store.menuBarTitle(at: now) == "C: 81%", "remaining")
    await check(d.bool(forKey: "showRemaining"), "persisted")
    await store.refresh()
    await check(store.menuBarTitle(at: now).hasSuffix("⚠︎"), "stale after failure")
    await check(store.isStale(at: now), "isStale")
    await check(store.nextDelay == 120, "backoff 60 -> 120")
    await store.refresh(); await store.refresh()
    await check(store.nextDelay == 480 , "backoff x8 = \(await store.nextDelay)")
    for _ in 0..<5 { await store.refresh() }
    await check(store.nextDelay == 600, "capped")
}
await test("store: stale when too old or reset passed; no overlap") {
    let d = UserDefaults(suiteName: "claudebarlimit.tests.\(UUID())")!
    let past = UsageReport(session: UsageMetric(label: "session", percentUsed: 50, resetText: "x", resetDate: now.addingTimeInterval(-10)), weekly: nil, extraWeekly: [])
    let store = await UsageStore(service: Script([.success(past)]), defaults: d, clock: { now })
    await store.refresh()
    await check(store.isStale(at: now), "reset passed => stale")
    let slow = Script([.success(sample)], delay: 200_000_000)
    let s2 = await UsageStore(service: slow, defaults: d, clock: { now })
    async let a: Void = s2.refresh(); async let b: Void = s2.refresh(); _ = await (a, b)
    await check(slow.callCount() == 1, "overlapping refresh ignored (calls=\(await slow.callCount()))")
    await check(s2.isStale(at: now.addingTimeInterval(3600)), "old => stale")
}
await test("store: sound alerts at 80% and 95%, color level") {
    func report(_ p: Int) -> UsageReport { UsageReport(session: UsageMetric(label: "session", percentUsed: p, resetText: nil, resetDate: nil), weekly: nil, extraWeekly: []) }
    await check(AlertLevel(percentUsed: 79) == .normal && AlertLevel(percentUsed: 80) == .warning && AlertLevel(percentUsed: 95) == .critical, "thresholds")
    let d = UserDefaults(suiteName: "claudebarlimit.tests.\(UUID())")!
    let seq = [50, 80, 85, 96, 99, 10, 97].map { Result<UsageReport, UsageError>.success(report($0)) }
    nonisolated(unsafe) var played: [AlertLevel] = []
    let store = await UsageStore(service: Script(seq), defaults: d, clock: { now }, playAlert: { played.append($0) })
    await MainActor.run { store.soundAlerts = true }
    await check(d.bool(forKey: "soundAlerts"), "sound persisted")
    for _ in 0..<7 { await store.refresh() }
    await check(played == [.warning, .critical, .critical], "played once per crossing, re-armed after drop: \(played)")
    await check(store.titleAlertLevel == .normal, "color off by default")
    await MainActor.run { store.colorAlerts = true }
    await check(store.titleAlertLevel == .critical && d.bool(forKey: "colorAlerts"), "color on at 97%")
    await MainActor.run { store.soundAlerts = false }
    let s2 = await UsageStore(service: Script([.success(report(90))]), defaults: d, clock: { now }, playAlert: { played.append($0) })
    await s2.refresh()
    await check(played.count == 3, "no sound when disabled")
}
await test("formatting") {
    await check(Formatting.countdown(to: now.addingTimeInterval(2*3600+14*60+5), from: now) == "2h 14m", "h m")
    await check(Formatting.countdown(to: now.addingTimeInterval(3*86400+4*3600), from: now) == "3d 4h", "d h")
    await check(Formatting.countdown(to: now.addingTimeInterval(20), from: now) == "<1m", "<1m")
    let raw = UsageMetric(label: "s", percentUsed: 1, resetText: "weird text", resetDate: nil)
    await check(Formatting.resetLine(raw, now: now) == "Resets weird text", "raw")
}

print(failures == 0 ? "\nAll \(checks) checks passed." : "\n\(failures) of \(checks) checks FAILED.")
exit(failures == 0 ? 0 : 1)
