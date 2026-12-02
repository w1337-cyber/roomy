import Foundation
import SwiftUI

enum Mood {
    case happy, okay, tight

    var colors: [Color] {
        switch self {
        case .happy: return [Color(red: 1.00, green: 0.80, blue: 0.52), Color(red: 1.00, green: 0.52, blue: 0.42)]
        case .okay: return [Color(red: 1.00, green: 0.74, blue: 0.40), Color(red: 0.98, green: 0.46, blue: 0.30)]
        case .tight: return [Color(red: 0.98, green: 0.62, blue: 0.55), Color(red: 0.90, green: 0.32, blue: 0.38)]
        }
    }

    /// Mouth curve: 1 is a smile, negative is worried.
    var smile: CGFloat {
        switch self { case .happy: return 1; case .okay: return 0.3; case .tight: return -0.7 }
    }
}

/// Judged in gigabytes, not percent: 43 GB free on a 500 GB disk is fine, and a percent
/// rule called it tight (2 Dec 2026). Unknown sizes count as tight: a check that cannot
/// measure says "look", not "all good".
func moodFor(free: Int64, total: Int64) -> Mood {
    let gb: Int64 = 1_000_000_000
    guard total > 0, free >= 0 else { return .tight }
    if free < 15 * gb { return .tight }
    if free < 40 * gb { return .okay }
    return .happy
}

@MainActor
final class Buddy: ObservableObject {
    enum Phase: Equatable {
        case hello, scanning, found, list, cleaning, nothing
        case done(deleted: Int64, trashed: Int64, skipped: Int)
    }

    @Published var phase: Phase = .hello
    @Published var categories: [Category] = []
    @Published var free: Int64 = 0
    @Published var total: Int64 = 0
    var onHide: () -> Void = {}

    init() { refreshDisk() }

    var mood: Mood { moodFor(free: free, total: total) }

    var busy: Bool { phase == .scanning || phase == .cleaning }
    var selectedBytes: Int64 { categories.filter(\.selected).reduce(0) { $0 + $1.bytes } }
    var selectedHasPersonal: Bool { categories.contains { $0.selected && $0.kind == .personal && $0.bytes > 0 } }

    func refreshDisk() {
        let d = Scanner.disk()
        free = d.free
        total = d.total
    }

    func scan() {
        phase = .scanning
        Task.detached(priority: .userInitiated) {
            let found = Scanner.scanAll().filter { $0.bytes > 0 }
            await MainActor.run {
                self.categories = found
                self.phase = found.isEmpty ? .nothing : .found
            }
        }
    }

    func toggle(_ id: String) {
        guard let i = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[i].selected.toggle()
    }

    func clean() {
        let chosen = categories.filter(\.selected)
        guard !chosen.isEmpty else { return }
        phase = .cleaning
        Task.detached(priority: .userInitiated) {
            let r = Cleaner.clean(chosen)
            await MainActor.run {
                self.categories = []
                self.refreshDisk()
                self.phase = .done(deleted: r.deleted, trashed: r.trashed, skipped: r.skipped)
            }
        }
    }

    func reset() { phase = .hello; refreshDisk() }
    func hide() { onHide(); if !busy { phase = .hello } }
}
