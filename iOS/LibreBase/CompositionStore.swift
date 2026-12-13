//
//  CompositionStore.swift
//  LibreBase
//
//  Created by Michel Storms on 13/12/2026.
//

import Foundation

/// The body composition the scale reported for one weigh-in.
struct StoredComposition: Codable, Equatable {
    var weightKg: Double
    var fatPct: Double?
    var waterPct: Double?
    var musclePct: Double?
    var bonePct: Double?
    var heartRateBpm: Double?

    /// Lean body mass derived from body fat, as saved to Apple Health.
    var leanMassKg: Double? { fatPct.map { weightKg * (1 - $0 / 100) } }
}

/// Body composition for each saved weigh-in, kept on this iPhone (#86). Apple
/// Health has no types for water, muscle and bone, so without this they would
/// only be seen on the main screen until the app closes. Entries are keyed by
/// the weigh-in's time, which is also the Health sample's time, so History can
/// match them to the weights it reads back from Health.
@MainActor
final class CompositionStore {
    static let shared = CompositionStore()

    private let url: URL?
    private var entries: [Int: StoredComposition] = [:]
    /// False until the file has been read (or found missing). Before the first
    /// unlock after a restart, a background relaunch can't read it; writing then
    /// would replace every stored weigh-in, so loading is retried first.
    private var loaded = false

    /// `url` nil keeps the store in memory only (tests).
    init(url: URL? = CompositionStore.defaultURL) {
        self.url = url
        loadIfNeeded()
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        guard let url else { loaded = true; return }
        guard FileManager.default.fileExists(atPath: url.path) else { loaded = true; return }
        // Unreadable (data protection): try again on the next access.
        guard let data = try? Data(contentsOf: url) else { return }
        // Readable but corrupt: start over rather than never save again.
        let decoded = (try? JSONDecoder().decode([String: StoredComposition].self, from: data)) ?? [:]
        let stored = Dictionary(decoded.compactMap { k, v in Int(k).map { ($0, v) } }, uniquingKeysWith: { a, _ in a })
        let pending = entries
        // Anything recorded while the file was unreadable wins over what it held.
        entries = stored.merging(pending) { _, new in new }
        loaded = true
        if !pending.isEmpty { save() }
    }

    nonisolated static var defaultURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("compositions.json")
    }

    func record(_ composition: BodyComposition, weightKg: Double, at date: Date) {
        guard !composition.isEmpty else { return }
        loadIfNeeded()
        entries[key(date)] = StoredComposition(weightKg: weightKg, fatPct: composition.fatPct,
                                               waterPct: composition.waterPct, musclePct: composition.musclePct,
                                               bonePct: composition.bonePct, heartRateBpm: composition.heartRateBpm)
        save()
    }

    /// The composition saved for a weigh-in at `date`. A second either side
    /// absorbs any rounding of the time in Health.
    func composition(at date: Date) -> StoredComposition? {
        loadIfNeeded()
        let k = key(date)
        return entries[k] ?? entries[k - 1] ?? entries[k + 1]
    }

    func remove(at date: Date) {
        loadIfNeeded()
        let k = key(date)
        guard entries.removeValue(forKey: k) != nil
            || entries.removeValue(forKey: k - 1) != nil
            || entries.removeValue(forKey: k + 1) != nil else { return }
        save()
    }

    private func key(_ date: Date) -> Int { Int(date.timeIntervalSince1970.rounded()) }

    private func save() {
        // Still unreadable: keep the new entry in memory rather than overwrite.
        guard let url, loaded else { return }
        let encoded = Dictionary(uniqueKeysWithValues: entries.map { (String($0.key), $0.value) })
        guard let data = try? JSONEncoder().encode(encoded) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
