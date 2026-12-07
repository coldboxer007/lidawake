// Lidawake menu bar app. All the real work is done by the `lidawake` script; this file only shows its state and calls it.
import SwiftUI
import ServiceManagement

struct Status: Decodable, Equatable {
    var mode: String, held: Bool, open: Int, working: Int
    var temp: Int?, battery: Int?, plugged: Bool, `guard`: String, installed: Bool
}

enum Mode: String, CaseIterable, Identifiable {
    case off, auto, keep, always
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String { ["off": "moon.zzz.fill", "auto": "sparkles", "keep": "terminal.fill", "always": "infinity"][rawValue]! }
    var blurb: String {
        switch self {
        case .off: "Sleeps normally"
        case .auto: "While Claude is working"
        case .keep: "While any session is open"
        case .always: "Until you turn it off"
        }
    }
    var args: [String] {
        switch self {
        case .off: ["stop"]
        case .auto: ["start"]
        case .keep: ["start", "--keep"]
        case .always: ["start", "--always"]
        }
    }
}

let sun = LinearGradient(colors: [Color(red: 1, green: 0.74, blue: 0.2), Color(red: 1, green: 0.45, blue: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
let night = LinearGradient(colors: [Color(red: 0.45, green: 0.5, blue: 1), Color(red: 0.55, green: 0.36, blue: 0.96)], startPoint: .topLeading, endPoint: .bottomTrailing)
let warn = LinearGradient(colors: [Color(red: 1, green: 0.42, blue: 0.3), Color(red: 0.9, green: 0.2, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)

@MainActor final class Model: ObservableObject {
    @Published var status: Status?
    @Published var log: [String] = []
    @Published var pending: Mode?
    @Published var error: String?
    @Published var atLogin = SMAppService.mainApp.status == .enabled

    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".lidawake")
    var bundled: String { Bundle.main.path(forResource: "lidawake", ofType: nil) ?? "" }
    // The installed copy is the one launchd and the hooks run, so talk to that one when it exists.
    var script: String {
        let p = dir.appendingPathComponent("lidawake").path
        return FileManager.default.isExecutableFile(atPath: p) ? p : bundled
    }
    var mode: Mode { pending ?? Mode(rawValue: status?.mode ?? "off") ?? .off }

    init() { Task { while true { await refresh(); try? await Task.sleep(for: .seconds(4)) } } }

    nonisolated static func run(_ script: String, _ args: [String]) -> (Int32, String) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script] + args
        p.standardOutput = out; p.standardError = out
        do { try p.run() } catch { return (1, error.localizedDescription) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    func refresh() async {
        let s = script
        let (_, out) = await Task.detached { Model.run(s, ["status", "--json"]) }.value
        if let st = try? JSONDecoder().decode(Status.self, from: Data(out.utf8)), st != status { status = st }
        let text = (try? String(contentsOf: dir.appendingPathComponent("log"), encoding: .utf8)) ?? ""
        let lines = Array(text.split(separator: "\n").suffix(4).reversed().map(String.init))
        if lines != log { log = lines }
    }

    func set(_ m: Mode) {
        guard m != mode, pending == nil else { return }
        pending = m; error = nil
        let s = script
        Task {
            let (code, out) = await Task.detached { Model.run(s, m.args) }.value
            if code != 0 { error = out.split(separator: "\n").first.map(String.init) ?? "lidawake exited with \(code)" }
            await refresh()
            pending = nil
        }
    }

    // Setup needs the user's password for one sudoers rule, so it runs in Terminal where they can see and type it.
    func install() {
        let q = "'" + bundled.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Lidawake Setup.command")
        let body = "#!/bin/sh\nclear\nsh \(q) install\necho\necho 'You can close this window and go back to the Lidawake menu.'\n"
        do {
            try body.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
        } catch { self.error = error.localizedDescription }
    }

    func toggleLogin(_ on: Bool) {
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch { self.error = error.localizedDescription }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: views

struct Panel: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Header(s: m.status, mode: m.mode)
            if let s = m.status, !s.installed {
                Setup(m: m)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(Mode.allCases) { mode in ModeCard(mode: mode, on: m.mode == mode, busy: m.pending == mode) { m.set(mode) } }
                }
            }
            if let g = m.status?.guard, !g.isEmpty, m.mode != .off { Banner(text: "Holding off: \(g). Cool it down or plug in and it picks up again.") }
            if let e = m.error { Banner(text: e) }
            if let s = m.status { Stats(s: s) }
            if !m.log.isEmpty { Activity(lines: m.log) }
            Divider().opacity(0.5)
            HStack {
                Toggle("Open at login", isOn: Binding(get: { m.atLogin }, set: { m.toggleLogin($0) }))
                    .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                    .keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: 330)
        .task { await m.refresh() }
    }
}

struct Header: View {
    let s: Status?, mode: Mode
    var guarded: Bool { !(s?.guard.isEmpty ?? true) && mode != .off }
    var held: Bool { s?.held ?? false }
    var title: String { held ? "Awake" : guarded ? "Holding off" : mode == .off ? "Sleeping normally" : "Standing by" }
    var subtitle: String {
        if s?.installed == false { return "One-time setup needed" }
        if held { return "Close the lid. This Mac keeps working." }
        switch mode {
        case .off: return "Pick a mode to stay awake with the lid closed"
        case .auto: return "Holds awake the moment Claude starts working"
        case .keep: return "Holds awake once a Claude session opens"
        case .always: return "Holding as soon as it is safe"
        }
    }
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(guarded ? warn : held ? sun : night).frame(width: 44, height: 44)
                    .shadow(color: (held ? Color.orange : Color.purple).opacity(0.45), radius: held ? 10 : 4)
                Image(systemName: guarded ? "thermometer.high" : held ? "sun.max.fill" : "moon.stars.fill")
                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    .symbolEffect(.pulse, isActive: held)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17, weight: .semibold, design: .rounded))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .animation(.spring(duration: 0.4), value: held)
    }
}

struct ModeCard: View {
    let mode: Mode, on: Bool, busy: Bool, action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: mode.symbol).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(mode == .off ? night : sun))
                    Spacer()
                    if busy { ProgressView().controlSize(.mini).tint(.white) }
                }
                Text(mode.title).font(.system(size: 13, weight: .semibold))
                Text(mode.blurb).font(.system(size: 10)).opacity(0.75).lineLimit(1)
            }
            .foregroundStyle(on ? .white : .primary)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(on ? AnyShapeStyle(mode == .off ? night : sun) : AnyShapeStyle(Color.primary.opacity(hover ? 0.09 : 0.05)))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .animation(.spring(duration: 0.3), value: on)
        .accessibilityLabel("\(mode.title): \(mode.blurb)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Stats: View {
    let s: Status
    var body: some View {
        HStack(spacing: 8) {
            Tile(symbol: "terminal", value: "\(s.working)/\(s.open)", label: "working / open")
            if let b = s.battery {
                Tile(symbol: s.plugged ? "bolt.fill" : "battery.75", value: "\(b)%", label: s.plugged ? "plugged in" : "on battery",
                     alert: !s.plugged && b <= 20)
            }
            if let t = s.temp { Tile(symbol: "thermometer.medium", value: "\(t)°C", label: "battery temp", alert: t >= 40) }
        }
    }
}

struct Tile: View {
    let symbol: String, value: String, label: String
    var alert = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(alert ? .red : .secondary)
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(alert ? .red : .primary)
            Text(label).font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct Activity: View {
    let lines: [String]
    // log lines look like "2026-12-07 22:05:28 holding awake (auto, 1 active)"
    func split(_ l: String) -> (String, String) {
        let parts = l.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count == 3 else { return ("", l) }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"  // local time, like the log
        let today = parts[0] == f.string(from: .now)
        let when = today ? String(parts[1].prefix(5)) : String(parts[0].dropFirst(5)).replacingOccurrences(of: "-", with: "/")
        return (when, parts[2])
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("RECENT").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).kerning(0.8)
            ForEach(lines, id: \.self) { l in
                let (when, what) = split(l)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(when).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).frame(width: 38, alignment: .leading)
                    Text(what).font(.system(size: 11)).lineLimit(1).truncationMode(.tail)
                }
            }
        }
    }
}

struct Banner: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.white)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(warn, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct Setup: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lidawake asks for your Mac password once, to allow a single command without a password: `pmset -a disablesleep`. Nothing else runs as root, and sleep is restored at every boot.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button { m.install() } label: {
                Text("Set up in Terminal…").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(sun, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }.buttonStyle(.plain)
        }
    }
}

#if !SNAPSHOT  // tools/snapshot.swift brings its own entry point
@main
#endif
struct LidawakeApp: App {
    @StateObject var m = Model()
    var icon: String {
        guard let s = m.status, s.installed else { return "moon.zzz" }
        if !s.guard.isEmpty && s.mode != "off" { return "thermometer.high" }
        return s.held ? "sun.max.fill" : s.mode == "off" ? "moon.zzz" : "sun.min"
    }
    var body: some Scene {
        MenuBarExtra { Panel(m: m) } label: { Image(systemName: icon) }
            .menuBarExtraStyle(.window)
    }
}
