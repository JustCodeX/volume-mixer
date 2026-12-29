import AppKit
import CoreAudio
import Foundation

struct AudioApp: Identifiable, Equatable {
    let id: pid_t              // PID der verantwortlichen App
    let key: String            // Bundle-ID oder Name – darunter wird die Lautstärke gespeichert
    let name: String
    let icon: NSImage?
    let processObjectIDs: [AudioObjectID]
    let isPlaying: Bool

    static func == (a: AudioApp, b: AudioApp) -> Bool {
        a.id == b.id && a.key == b.key && a.name == b.name &&
            a.processObjectIDs == b.processObjectIDs && a.isPlaying == b.isPlaying
    }
}

@MainActor
final class MixerModel: ObservableObject {
    static let maxVolume: Float = 1.5

    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var systemVolume: Float?
    @Published private(set) var errorMessage: String?

    private var volumes: [String: Float]
    private var muted: Set<String>
    private var taps: [pid_t: AppTap] = [:]
    private var failedApps: Set<pid_t> = []
    private var seenPlaying: Set<pid_t> = []
    private var timer: Timer?
    private let defaults = UserDefaults.standard

    init() {
        volumes = defaults.dictionary(forKey: "volumes") as? [String: Float] ?? [:]
        muted = Set(defaults.stringArray(forKey: "muted") ?? [])
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    // MARK: - Öffentliche API für die UI

    func volume(for app: AudioApp) -> Float { volumes[app.key] ?? 1.0 }
    func isMuted(_ app: AudioApp) -> Bool { muted.contains(app.key) }

    func setVolume(_ value: Float, for app: AudioApp) {
        var v = min(max(value, 0), Self.maxVolume)
        if abs(v - 1) < 0.03 { v = 1 } // bei 100 % einrasten
        volumes[app.key] = v == 1 ? nil : v
        defaults.set(volumes, forKey: "volumes")
        failedApps.remove(app.id)
        objectWillChange.send()
        syncTap(for: app, allowTeardown: false)
    }

    func toggleMute(_ app: AudioApp) {
        if muted.contains(app.key) { muted.remove(app.key) } else { muted.insert(app.key) }
        defaults.set(Array(muted), forKey: "muted")
        failedApps.remove(app.id)
        objectWillChange.send()
        syncTap(for: app, allowTeardown: false)
    }

    func setSystemVolume(_ value: Float) {
        SystemVolume.set(value)
        systemVolume = value
    }

    func resetAll() {
        volumes.removeAll()
        muted.removeAll()
        defaults.set(volumes, forKey: "volumes")
        defaults.set([String](), forKey: "muted")
        objectWillChange.send()
        refresh()
    }

    // MARK: - Abgleich

    private func effectiveGain(for app: AudioApp) -> Float {
        isMuted(app) ? 0 : volume(for: app)
    }

    func refresh() {
        let newApps = scanApps()
        if newApps != apps { apps = newApps }

        if let v = SystemVolume.get(), v != systemVolume { systemVolume = v }

        // Taps verschwundener Apps entfernen
        let alive = Set(newApps.map(\.id))
        for pid in taps.keys where !alive.contains(pid) {
            taps[pid]?.stop()
            taps[pid] = nil
        }
        failedApps.formIntersection(alive)

        for app in newApps { syncTap(for: app, allowTeardown: true) }
    }

    private func syncTap(for app: AudioApp, allowTeardown: Bool) {
        let gain = effectiveGain(for: app)
        let output = AudioObjectID.defaultOutputDevice

        if gain == 1 {
            // Wieder 100 %: Tap entfernen, App spielt wieder direkt (nur im Timer, damit
            // das Ziehen über 100 % hinweg nicht ständig Taps auf- und abbaut).
            if allowTeardown, let tap = taps.removeValue(forKey: app.id) { tap.stop() }
            if let tap = taps[app.id] { tap.gain = 1 }
            return
        }

        if let tap = taps[app.id],
           tap.processObjectIDs == app.processObjectIDs,
           tap.outputDeviceID == output {
            tap.gain = gain
            return
        }

        guard !failedApps.contains(app.id), output != kAudioObjectUnknown else { return }

        // Neu aufbauen (neue App, neue Helper-Prozesse oder anderes Ausgabegerät)
        taps[app.id]?.stop()
        taps[app.id] = nil
        do {
            taps[app.id] = try AppTap(processObjectIDs: app.processObjectIDs, outputDeviceID: output, gain: gain)
            errorMessage = nil
        } catch {
            failedApps.insert(app.id)
            errorMessage = "„\(app.name)“: \(error). Ist unter Systemeinstellungen › Datenschutz & Sicherheit › Bildschirm- & Systemaudioaufnahme der Zugriff erlaubt?"
        }
    }

    // MARK: - Audio-Prozesse einsammeln

    private func scanApps() -> [AudioApp] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var groups: [pid_t: (objects: [AudioObjectID], playing: Bool)] = [:]

        for object in AudioObjectID.system.readArray(kAudioHardwarePropertyProcessObjectList) {
            let pid: pid_t = object.read(kAudioProcessPropertyPID, default: -1)
            guard pid > 0, pid != ownPID else { continue }
            let owner = responsiblePID(for: pid)
            guard owner != ownPID else { continue }
            let playing: UInt32 = object.read(kAudioProcessPropertyIsRunningOutput, default: 0)
            var group = groups[owner] ?? ([], false)
            group.objects.append(object)
            group.playing = group.playing || playing != 0
            groups[owner] = group
        }

        seenPlaying.formIntersection(groups.keys)
        for (pid, group) in groups where group.playing { seenPlaying.insert(pid) }

        var result: [AudioApp] = []
        for (pid, group) in groups {
            let running = NSRunningApplication(processIdentifier: pid)
            let key = running?.bundleIdentifier ?? running?.localizedName ?? processName(for: pid) ?? "pid-\(pid)"
            // Anzeigen, wenn die App gerade spielt, in dieser Sitzung schon gespielt hat
            // oder für sie eine eigene Lautstärke gespeichert ist.
            let hasSetting = volumes[key] != nil || muted.contains(key)
            guard seenPlaying.contains(pid) || (hasSetting && running != nil) else { continue }
            result.append(AudioApp(
                id: pid,
                key: key,
                name: running?.localizedName ?? processName(for: pid) ?? key,
                icon: running?.icon,
                processObjectIDs: group.objects.sorted(),
                isPlaying: group.playing
            ))
        }
        return result.sorted {
            if $0.isPlaying != $1.isPlaying { return $0.isPlaying }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}
