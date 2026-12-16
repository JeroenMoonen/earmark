// Earmark: menu bar app that sends each app's audio to the output you pick.
// Apps left on "Default" follow the normal macOS output.
import AppKit
import CoreAudio
import EarmarkCore
import ServiceManagement
import SwiftUI

struct AudioApp: Identifiable { let id: String; let name: String; let icon: NSImage; let processes: [AudioObjectID] }

@Observable final class Model {
    var apps: [AudioApp] = []
    var devices: [Device] = []
    var defaultUID: String?
    var blocked = false
    var routes: [String: String] = UserDefaults.standard.dictionary(forKey: "routes") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(routes, forKey: "routes"); refresh() }
    }
    /// Per-app volume 0...1; missing means 100%.
    var volumes: [String: Double] = UserDefaults.standard.dictionary(forKey: "volumes") as? [String: Double] ?? [:] {
        didSet { UserDefaults.standard.set(volumes, forKey: "volumes"); refresh() }
    }
    private var routers: [String: Router] = [:]
    private var seen: Set<String> = []
    private let me = Bundle.main.bundlePath

    init() {
        refresh()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        devices = outputDevices()
        var groups: [String: [AudioObjectID]] = [:]
        for p in ids(system, kAudioHardwarePropertyProcessObjectList) {
            let app = appPath(path(pid_t(bitPattern: uint(p, kAudioProcessPropertyPID))))
            guard !app.isEmpty, app != me else { continue }
            groups[app, default: []].append(p)
            if uint(p, kAudioProcessPropertyIsRunningOutput) != 0 { seen.insert(app) }
        }
        // Show apps that played sound this session, plus routed ones that are running.
        apps = groups.filter { seen.contains($0.key) || routes[$0.key] != nil || volumes[$0.key] != nil }.map { app, procs in
            AudioApp(id: app, name: FileManager.default.displayName(atPath: app).replacingOccurrences(of: ".app", with: ""),
                     icon: NSWorkspace.shared.icon(forFile: app), processes: procs.sorted())
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        // An app goes through Earmark when it has its own device or a volume other than 100%.
        // Volume-only apps go to whatever the macOS default output is right now.
        let fallback = defaultOutputUID()
        defaultUID = fallback
        for app in Set(routers.keys).union(routes.keys).union(volumes.keys) {
            let procs = groups[app]?.sorted() ?? []
            let volume = volumes[app] ?? 1
            guard !procs.isEmpty, let uid = routes[app] ?? (volume < 1 ? fallback : nil) else {
                routers.removeValue(forKey: app)?.stop(); continue
            }
            let live = devices.contains { $0.uid == uid }
            if let r = routers[app], r.deviceUID == uid, r.live == live, r.update(procs) { r.volume = Float(volume); continue }
            routers.removeValue(forKey: app)?.stop()
            routers[app] = Router(processes: procs, deviceUID: uid, live: live)
            routers[app]?.volume = Float(volume)
        }
        blocked = routers.values.contains { $0.blocked }
    }

    func stopAll() { routers.values.forEach { $0.stop() } }
}

let menuBarIcons = ["speaker.wave.2", "headphones", "airpodspro", "hifispeaker", "waveform", "bookmark.fill", "ear", "music.note"]

struct MenuView: View {
    let apps: [AudioApp]
    let devices: [Device]
    let defaultUID: String?
    @Binding var routes: [String: String]
    @Binding var volumes: [String: Double]
    let blocked: Bool
    let quit: () -> Void
    @State private var startAtLogin = SMAppService.mainApp.status == .enabled
    @AppStorage("icon") private var icon = menuBarIcons[0]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Earmark").font(.headline)
            if blocked {
                Text("macOS blocks audio capture. Allow Earmark in System Settings > Privacy & Security > Screen & System Audio Recording.")
                    .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if apps.isEmpty { Text("No apps playing sound yet").foregroundStyle(.secondary) }
            ForEach(apps) { app in
                HStack(alignment: .top, spacing: 10) {
                    Image(nsImage: app.icon).resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(app.name).fontWeight(.medium).lineLimit(1)
                            Spacer()
                            Picker("", selection: Binding(
                                get: { routes[app.id] ?? "" },
                                set: { routes[app.id] = $0.isEmpty ? nil : $0 })) {
                                Text("Default").tag("")
                                ForEach(devices, id: \.uid) { Text($0.name).tag($0.uid) }
                                // Keep a chosen but disconnected device visible (its app stays muted until it returns).
                                if let uid = routes[app.id], !devices.contains(where: { $0.uid == uid }) {
                                    Text("Disconnected device").tag(uid)
                                }
                            }.labelsHidden().fixedSize().controlSize(.small)
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "speaker.wave.1.fill").font(.caption).foregroundStyle(.secondary)
                            Slider(value: Binding(
                                get: { volumes[app.id] ?? 1 },
                                set: { volumes[app.id] = $0 >= 0.995 ? nil : $0 }), in: 0...1)
                                .controlSize(.small)
                            Text("\(Int(((volumes[app.id] ?? 1) * 100).rounded()))%")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                        }
                        // The slider sits on top of the output's own macOS volume (one per device), so say when that is lower.
                        if let d = devices.first(where: { $0.uid == (routes[app.id] ?? defaultUID) }), let v = d.volume, v < 0.995 {
                            Text("\(d.name) is at \(Int((v * 100).rounded()))% in macOS")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(10)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            }
            Divider().padding(.top, 2)
            HStack(spacing: 2) {
                Text("Menu bar icon").foregroundStyle(.secondary)
                Spacer()
                ForEach(menuBarIcons, id: \.self) { name in
                    Button { icon = name } label: {
                        Image(systemName: name).frame(width: 26, height: 22)
                            .background(icon == name ? Color.accentColor.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                Toggle("Start at login", isOn: $startAtLogin).toggleStyle(.checkbox)
                Spacer()
                // Quick swap: e.g. AirPods out, everything back to the normal output. Volumes are kept.
                Button("All to Default") { routes = [:] }.disabled(routes.isEmpty)
                Button("Quit", action: quit).help("Quit Earmark; all apps go back to the default output")
            }
        }
        .padding(14).frame(width: 360)
        .onChange(of: startAtLogin) { _, on in
            do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
            catch { startAtLogin = SMAppService.mainApp.status == .enabled }  // show the real state if macOS refused
        }
    }
}

struct EarmarkApp: App {
    @State private var model = Model()
    @AppStorage("icon") private var icon = menuBarIcons[0]

    var body: some Scene {
        MenuBarExtra("Earmark", systemImage: icon) {
            MenuView(apps: model.apps, devices: model.devices, defaultUID: model.defaultUID, routes: $model.routes, volumes: $model.volumes, blocked: model.blocked) {
                model.stopAll(); NSApp.terminate(nil)
            }
        }
        .menuBarExtraStyle(.window)
    }
}

@main enum Main {
    static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            snapshot(to: CommandLine.arguments[i + 1]); return
        }
        EarmarkApp.main()
    }

    /// Renders the menu with sample data to a PNG (used for the README screenshot).
    static func snapshot(to file: String) {
        _ = NSApplication.shared
        let sample = [("Brave Browser", "airpods"), ("Slack", ""), ("Spotify", "speakers")]
        let apps = sample.map { name, _ in
            let p = "/Applications/\(name).app"
            return AudioApp(id: p, name: name, icon: NSWorkspace.shared.icon(forFile: p), processes: [])
        }
        let devices = [Device(uid: "speakers", name: "MacBook Pro Speakers", volume: 0.5), Device(uid: "airpods", name: "AirPods Pro", volume: 0.75)]
        var routes = [String: String]()
        for (app, (_, uid)) in zip(apps, sample) where !uid.isEmpty { routes[app.id] = uid }

        let view = NSHostingView(rootView: MenuView(apps: apps, devices: devices, defaultUID: "speakers", routes: .constant(routes),
                                                   volumes: .constant([apps[1].id: 0.35]), blocked: false) {}
            .background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
    }
}
