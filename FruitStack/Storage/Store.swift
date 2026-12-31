import Foundation
import FruitStackCore

/// Player settings (spec 7.3).
struct Settings: Codable, Equatable {
    /// Music is off by default; players can turn it up in Settings.
    var musicVolume: Double = 0
    var sfxVolume: Double = 0.8
    var reducedMotion = false
    var showGuide = true
    var showSymbols = false
    var haptics = true
    var hasSeenHowToPlay = false
    var themeID = ThemeManager.defaultID

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        musicVolume = (try? c.decodeIfPresent(Double.self, forKey: .musicVolume)) ?? d.musicVolume
        sfxVolume = (try? c.decodeIfPresent(Double.self, forKey: .sfxVolume)) ?? d.sfxVolume
        reducedMotion = (try? c.decodeIfPresent(Bool.self, forKey: .reducedMotion)) ?? d.reducedMotion
        showGuide = (try? c.decodeIfPresent(Bool.self, forKey: .showGuide)) ?? d.showGuide
        showSymbols = (try? c.decodeIfPresent(Bool.self, forKey: .showSymbols)) ?? d.showSymbols
        haptics = (try? c.decodeIfPresent(Bool.self, forKey: .haptics)) ?? d.haptics
        hasSeenHowToPlay = (try? c.decodeIfPresent(Bool.self, forKey: .hasSeenHowToPlay)) ?? d.hasSeenHowToPlay
        themeID = (try? c.decodeIfPresent(String.self, forKey: .themeID)) ?? d.themeID
        musicVolume = min(max(musicVolume, 0), 1)
        sfxVolume = min(max(sfxVolume, 0), 1)
    }
}

struct ScoreEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var score: Int
    var date: Date
    var largestTier: Int
}

/// Lifetime statistics (spec 7.2).
struct Stats: Codable, Equatable {
    var gamesPlayed = 0
    var totalMerges = 0
    var watermelonsMade = 0
    var watermelonPairsCleared = 0
    var longestChain = 0
    var totalScore = 0

    var averageScore: Int { gamesPlayed > 0 ? totalScore / gamesPlayed : 0 }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gamesPlayed = (try? c.decodeIfPresent(Int.self, forKey: .gamesPlayed)) ?? 0
        totalMerges = (try? c.decodeIfPresent(Int.self, forKey: .totalMerges)) ?? 0
        watermelonsMade = (try? c.decodeIfPresent(Int.self, forKey: .watermelonsMade)) ?? 0
        watermelonPairsCleared = (try? c.decodeIfPresent(Int.self, forKey: .watermelonPairsCleared)) ?? 0
        longestChain = (try? c.decodeIfPresent(Int.self, forKey: .longestChain)) ?? 0
        totalScore = (try? c.decodeIfPresent(Int.self, forKey: .totalScore)) ?? 0
    }
}

/// Versioned envelope so later releases can migrate (D-5).
private struct Envelope<T: Codable>: Codable {
    var version: Int
    var data: T
}

/// JSON files in Application Support. Missing or damaged files fall back to defaults (D-4).
final class Store {
    static let version = 1
    let directory: URL

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.directory = base.appendingPathComponent("FruitStack", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    private func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    private func load<T: Codable>(_ name: String, as: T.Type) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let env = try? dec.decode(Envelope<T>.self, from: data) else {
            // Damaged: keep a copy for diagnosis, then use defaults.
            try? FileManager.default.removeItem(at: url(name + ".bad"))
            try? FileManager.default.moveItem(at: url(name), to: url(name + ".bad"))
            return nil
        }
        // Future versions would migrate here based on env.version.
        return env.data
    }

    private func save<T: Codable>(_ value: T, _ name: String) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(Envelope(version: Store.version, data: value)) else { return }
        try? data.write(to: url(name), options: .atomic)
    }

    func loadSettings() -> Settings { load("settings.json", as: Settings.self) ?? Settings() }
    func saveSettings(_ s: Settings) { save(s, "settings.json") }

    func loadScores() -> [ScoreEntry] {
        let s = load("scores.json", as: [ScoreEntry].self) ?? []
        return Array(s.sorted { $0.score > $1.score }.prefix(10))
    }
    func saveScores(_ s: [ScoreEntry]) { save(s, "scores.json") }

    func loadStats() -> Stats { load("stats.json", as: Stats.self) ?? Stats() }
    func saveStats(_ s: Stats) { save(s, "stats.json") }

    func loadGame() -> GameSnapshot? {
        guard let snap = load("game.json", as: GameSnapshot.self),
              snap.version == GameSnapshot.currentVersion, snap.state == .playing else { return nil }
        return snap
    }
    func saveGame(_ s: GameSnapshot) { save(s, "game.json") }
    func clearGame() { try? FileManager.default.removeItem(at: url("game.json")) }
    var hasSavedGame: Bool { loadGame() != nil }
}
