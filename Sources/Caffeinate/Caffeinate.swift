import ServiceManagement
import SwiftUI

@main
struct CaffeinateApp: App {
    @State private var caffeine = Caffeine()

    var body: some Scene {
        MenuBarExtra {
            Panel(caffeine: caffeine)
        } label: {
            MenuBarIcon(caffeine: caffeine)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Model

/// How long to stay awake.
enum Choice: Hashable {
    case minutes(Int)
    case indefinitely

    static let presets: [Choice] = [.minutes(15), .minutes(30), .minutes(60), .minutes(120), .minutes(240), .indefinitely]

    /// Parses "90", "45m", "2h", "1h30" or "1.5h".
    init?(_ text: String) {
        let input = text.lowercased().filter { !$0.isWhitespace }
        guard let match = input.wholeMatch(of: /(?:(\d+(?:\.\d+)?)h)?(?:(\d+)m?)?/) else { return nil }
        let hours = match.1.flatMap { Double($0) } ?? 0
        let minutes = match.2.flatMap { Double($0) } ?? 0
        let total = Int((hours * 60 + minutes).rounded())
        guard total > 0 else { return nil }
        self = .minutes(total)
    }

    var title: String {
        switch self {
        case .minutes(let m): m.isMultiple(of: 60) ? "\(m / 60)h" : "\(m)m"
        case .indefinitely: "∞"
        }
    }

    var endDate: Date? {
        guard case .minutes(let m) = self else { return nil }
        return .now.addingTimeInterval(TimeInterval(m * 60))
    }
}

struct Option: Identifiable {
    let flag: Character
    let title: String
    let detail: String
    var id: Character { flag }

    static let all = [
        Option(flag: "d", title: "Display", detail: "Keep the screen on"),
        Option(flag: "i", title: "Idle sleep", detail: "Don't sleep when idle"),
        Option(flag: "s", title: "System sleep", detail: "Stay awake on power adapter"),
        Option(flag: "m", title: "Disk", detail: "Keep disks from idling"),
    ]
}

/// Runs `/usr/bin/caffeinate` with the enabled flags for the chosen duration.
@MainActor @Observable
final class Caffeine {
    /// Enabled flags as `caffeinate` takes them, e.g. "dis".
    var flags = UserDefaults.standard.string(forKey: "flags") ?? "dis" {
        didSet {
            UserDefaults.standard.set(flags, forKey: "flags")
            if let choice { run(choice, until: endDate) }  // apply to the running session
        }
    }

    private(set) var choice: Choice?
    private(set) var endDate: Date?
    private(set) var now = Date.now

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    var isRunning: Bool { choice != nil }

    var secondsLeft: Int? {
        endDate.map { max(0, Int($0.timeIntervalSince(now).rounded(.up))) }
    }

    func isOn(_ flag: Character) -> Bool { flags.contains(flag) }

    func set(_ flag: Character, on: Bool) {
        flags = String(Option.all.map(\.flag).filter { $0 == flag ? on : isOn($0) })
    }

    func start(_ choice: Choice) {
        run(choice, until: choice.endDate)
    }

    func stop() {
        process?.terminate()
        process = nil
        choice = nil
        endDate = nil
        ticker?.cancel()
    }

    private func run(_ choice: Choice, until end: Date?) {
        stop()
        guard !flags.isEmpty else { return }

        // -w makes caffeinate exit with this app, so a quit or crash never leaves it running.
        var arguments = ["-\(flags)", "-w", "\(getpid())"]
        if let end {
            arguments += ["-t", "\(max(1, Int(end.timeIntervalSinceNow.rounded())))"]
        }

        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/caffeinate")
        process.arguments = arguments
        process.terminationHandler = { [weak self] exited in
            let pid = exited.processIdentifier
            Task { @MainActor in self?.exited(pid) }
        }
        do { try process.run() } catch { return }

        self.process = process
        self.choice = choice
        endDate = end
        now = .now
        if end != nil {
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    self?.now = .now
                }
            }
        }
    }

    /// Resets the state when caffeinate times out or is killed from outside.
    private func exited(_ pid: Int32) {
        if process?.processIdentifier == pid { stop() }
    }
}

/// "1h 5m", "42m", "30s"
func compact(_ seconds: Int) -> String {
    if seconds < 60 { return "\(seconds)s" }
    let minutes = (seconds + 59) / 60
    return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
}

// MARK: - Views

struct MenuBarIcon: View {
    let caffeine: Caffeine
    @AppStorage("showTimer") private var showTimer = true

    var body: some View {
        if showTimer, let left = caffeine.secondsLeft {
            HStack {
                Image(systemName: "cup.and.saucer.fill")
                Text(compact(left))
            }
        } else {
            Image(systemName: caffeine.isRunning ? "cup.and.saucer.fill" : "cup.and.saucer")
        }
    }
}

struct Panel: View {
    let caffeine: Caffeine
    @AppStorage("showTimer") private var showTimer = true
    @State private var custom = ""
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            durations
            Divider()
            options
            Divider()
            settings
        }
        .padding(14)
        .frame(width: 270)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: caffeine.isRunning ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.title2)
                .foregroundStyle(caffeine.isRunning ? Color.orange : Color.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(caffeine.isRunning ? "Awake" : "Off").font(.headline)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if caffeine.isRunning {
                Button("Stop", action: caffeine.stop).controlSize(.small)
            }
        }
    }

    private var status: String {
        guard caffeine.isRunning else {
            return caffeine.flags.isEmpty ? "Turn on at least one option" : "Pick a duration"
        }
        guard let left = caffeine.secondsLeft, let end = caffeine.endDate else { return "Until you stop it" }
        return "\(compact(left)) left · until \(end.formatted(date: .omitted, time: .shortened))"
    }

    private var durations: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Choice.presets, id: \.self) { choice in
                    Button(choice.title) { caffeine.start(choice) }
                        .buttonStyle(Chip(selected: caffeine.choice == choice))
                }
            }
            HStack(spacing: 6) {
                TextField("Custom: 45m, 1h30, 90", text: $custom)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(startCustom)
                Button("Start", action: startCustom)
                    .disabled(Choice(custom) == nil)
            }
            .controlSize(.small)
        }
        .disabled(caffeine.flags.isEmpty)
    }

    private func startCustom() {
        guard let choice = Choice(custom) else { return }
        caffeine.start(choice)
        custom = ""
    }

    private var options: some View {
        VStack(spacing: 8) {
            ForEach(Option.all) { option in
                Toggle(isOn: Binding(get: { caffeine.isOn(option.flag) }, set: { caffeine.set(option.flag, on: $0) })) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.title)
                            Text(option.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(verbatim: "-\(option.flag)").font(.caption.monospaced()).foregroundStyle(.tertiary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Show timer in menu bar", isOn: $showTimer)
            Toggle("Open at login", isOn: $openAtLogin)
                .onChange(of: openAtLogin) { _, enable in
                    try? enable ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    openAtLogin = SMAppService.mainApp.status == .enabled
                }
            HStack {
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                    .controlSize(.small)
            }
        }
        .toggleStyle(.checkbox)
    }
}

struct Chip: ButtonStyle {
    let selected: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 26)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
                selected ? Color.accentColor : Color.primary.opacity(configuration.isPressed ? 0.15 : 0.07),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
    }
}
