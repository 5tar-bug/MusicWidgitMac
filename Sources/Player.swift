import AppKit
import SwiftUI

/// The music apps the widget can control.
enum MusicApp: String, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var name: String { self == .music ? "Music" : "Spotify" }

    /// Posted by each app whenever the track or play state changes.
    var changeNotification: Notification.Name {
        switch self {
        case .music: return Notification.Name("com.apple.Music.playerInfo")
        case .spotify: return Notification.Name("com.spotify.client.PlaybackStateChanged")
        }
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty
    }

    /// Returns "none", or: state, title, artist, album, duration, position, id, artwork URL,
    /// separated by ASCII 31. Spotify reports its duration in milliseconds.
    var statusScript: String {
        let trackID = self == .music ? "persistent ID" : "id"
        let artwork = self == .music ? "\"\"" : "(artwork url of theTrack)"
        return """
        set sep to character id 31
        tell application id "\(rawValue)"
            if player state is stopped then return "none"
            set playState to "playing"
            if player state is paused then set playState to "paused"
            try
                set theTrack to current track
                set output to playState & sep & (name of theTrack) & sep & (artist of theTrack)
                set output to output & sep & (album of theTrack) & sep & (duration of theTrack)
                set output to output & sep & (player position) & sep & (\(trackID) of theTrack)
                return output & sep & \(artwork)
            on error number errorNumber
                if errorNumber is -1743 then error number errorNumber
                return "none"
            end try
        end tell
        """
    }
}

/// Saves the current Music track's artwork to the path given as the first argument.
private let musicArtworkScript = """
on run argv
    tell application id "com.apple.Music"
        if (count of artworks of current track) is 0 then return "none"
        set imageData to raw data of artwork 1 of current track
    end tell
    set fileRef to open for access POSIX file (item 1 of argv) with write permission
    try
        set eof fileRef to 0
        write imageData to fileRef
        close access fileRef
    on error
        close access fileRef
        return "none"
    end try
    return "ok"
end run
"""

struct Track: Equatable {
    var app: MusicApp
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var artworkURL: URL?
}

struct ScriptResult {
    var output: String
    var error: String
    var succeeded: Bool
}

/// Runs AppleScript in a separate process, so a slow music app never freezes the widget.
enum ScriptRunner {
    private static let queue = DispatchQueue(label: "music-widget.applescript")

    static func run(_ source: String, arguments: [String] = []) async -> ScriptResult {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: runBlocking(source, arguments: arguments))
            }
        }
    }

    private static func runBlocking(_ source: String, arguments: [String]) -> ScriptResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source] + arguments
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do {
            try process.run()
        } catch {
            return ScriptResult(output: "", error: error.localizedDescription, succeeded: false)
        }
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ScriptResult(
            output: String(decoding: outputData, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\r\n")),
            error: String(decoding: errorData, as: UTF8.self),
            succeeded: process.terminationStatus == 0
        )
    }
}

@MainActor
final class Player: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    /// Set when macOS has blocked the widget from controlling this app.
    @Published private(set) var blockedApp: MusicApp?

    private var position: Double = 0
    private var positionDate = Date()
    private var isRefreshing = false
    private var needsRefresh = false
    private var pollTask: Task<Void, Never>?

    private struct Status {
        var track: Track
        var isPlaying: Bool
        var position: Double
    }

    func start() {
        for app in MusicApp.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: app.changeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in await self?.refresh() }
            }
        }
        // Notifications cover track changes; polling catches seeking and apps quitting.
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    /// Playback position at `date`, estimated from the last reading.
    func position(at date: Date) -> Double {
        let elapsed = isPlaying ? max(0, date.timeIntervalSince(positionDate)) : 0
        let current = position + elapsed
        guard let duration = track?.duration, duration > 0 else { return current }
        return min(current, duration)
    }

    // MARK: Controls

    func playPause() {
        position = position(at: Date())
        positionDate = Date()
        isPlaying.toggle()
        send("playpause")
    }

    func next() { send("next track") }
    func previous() { send("previous track") }

    func seek(to seconds: Double) {
        position = seconds
        positionDate = Date()
        objectWillChange.send()
        send("set player position to \(Int(seconds))")
    }

    func open(_ app: MusicApp) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.rawValue) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func send(_ command: String) {
        guard let app = track?.app, app.isRunning else { return }
        Task {
            _ = await ScriptRunner.run("tell application id \"\(app.rawValue)\" to \(command)")
            try? await Task.sleep(nanoseconds: 250_000_000)
            await refresh()
        }
    }

    // MARK: Reading state

    func refresh() async {
        if isRefreshing {
            needsRefresh = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            needsRefresh = false
            await readStatus()
        } while needsRefresh
    }

    private func readStatus() async {
        var found: [Status] = []
        var blocked: MusicApp?
        // Only ask apps that are already open: a script would launch them otherwise.
        for app in MusicApp.allCases where app.isRunning {
            let result = await ScriptRunner.run(app.statusScript)
            if result.succeeded {
                if let status = Self.parse(result.output, app: app) { found.append(status) }
            } else if result.error.contains("-1743") {
                blocked = app
            }
        }

        // Prefer whichever app is playing, then the one already shown.
        let chosen = found.first { $0.isPlaying && $0.track.app == track?.app }
            ?? found.first { $0.isPlaying }
            ?? found.first { $0.track.app == track?.app }
            ?? found.first

        blockedApp = chosen == nil ? blocked : nil
        position = chosen?.position ?? 0
        positionDate = Date()
        isPlaying = chosen?.isPlaying ?? false
        if track != chosen?.track {
            let isNewTrack = track?.id != chosen?.track.id || track?.app != chosen?.track.app
            track = chosen?.track
            if isNewTrack {
                artwork = nil
                if let newTrack = chosen?.track {
                    Task { await loadArtwork(for: newTrack) }
                }
            }
        }
    }

    private static func parse(_ output: String, app: MusicApp) -> Status? {
        let fields = output.components(separatedBy: "\u{1F}")
        guard fields.count == 8 else { return nil }
        // Some regions write decimals with a comma.
        func number(_ text: String) -> Double {
            Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
        }
        let duration = number(fields[4])
        let track = Track(
            app: app,
            id: fields[6],
            title: fields[1],
            artist: fields[2],
            album: fields[3],
            duration: app == .spotify ? duration / 1000 : duration,
            artworkURL: fields[7].isEmpty ? nil : URL(string: fields[7])
        )
        return Status(track: track, isPlaying: fields[0] == "playing", position: number(fields[5]))
    }

    private func loadArtwork(for track: Track) async {
        var image: NSImage?
        switch track.app {
        case .spotify:
            if let url = track.artworkURL,
               let (data, _) = try? await URLSession.shared.data(from: url) {
                image = NSImage(data: data)
            }
        case .music:
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("music-widget-\(UUID().uuidString)")
            let result = await ScriptRunner.run(musicArtworkScript, arguments: [file.path])
            if result.succeeded, result.output == "ok", let data = try? Data(contentsOf: file) {
                image = NSImage(data: data)
            }
            try? FileManager.default.removeItem(at: file)
        }
        // The track may have changed while the artwork was loading.
        if self.track?.id == track.id, self.track?.app == track.app { artwork = image }
    }
}
