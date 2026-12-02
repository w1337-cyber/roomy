import Foundation

/// One thing on disk that can be cleared, with its size measured on disk.
struct Item: Identifiable {
    let id = UUID()
    let url: URL
    let bytes: Int64
}

/// Regenerable things are deleted for good (apps rebuild them).
/// Personal things only ever go to the Trash, so the person can get them back.
enum Kind { case regenerable, personal }

struct Category: Identifiable {
    let id: String
    let title: String
    let detail: String
    let kind: Kind
    var items: [Item]
    var selected: Bool
    var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

enum Scanner {
    static let installerExtensions: Set<String> = ["dmg", "pkg", "xip", "iso"]
    static let installerAgeDays: Double = 14
    static let minimumCacheBytes: Int64 = 1_000_000

    /// Real home, or a fake one for the self-test.
    static var home: URL {
        if let fake = ProcessInfo.processInfo.environment["ROOMY_HOME"] { return URL(fileURLWithPath: fake) }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static func scanAll(home: URL = Scanner.home, now: Date = Date()) -> [Category] {
        func kids(_ path: String) -> [URL] { children(home.appendingPathComponent(path)) }
        let fm = FileManager.default

        let caches = kids("Library/Caches").filter { !Guard.isAppleCache($0) }

        var dev = kids("Library/Developer/Xcode/DerivedData") + kids("Library/Developer/CoreSimulator/Caches")
        for path in Guard.wholeDirs {
            let url = home.appendingPathComponent(path)
            if fm.fileExists(atPath: url.path) { dev.append(url) }
        }

        let cutoff = now.addingTimeInterval(-installerAgeDays * 86_400)
        let installers = kids("Downloads").filter { url in
            guard installerExtensions.contains(url.pathExtension.lowercased()) else { return false }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            // No date means we cannot tell its age, so it stays.
            guard let modified else { return false }
            return modified < cutoff
        }

        return [
            Category(id: "caches", title: "App caches", detail: "Apps rebuild these when they need them.",
                     kind: .regenerable, items: sized(caches, min: minimumCacheBytes), selected: true),
            Category(id: "dev", title: "Developer leftovers", detail: "Build files and package caches. Rebuilt on the next build.",
                     kind: .regenerable, items: sized(dev, min: minimumCacheBytes), selected: true),
            Category(id: "installers", title: "Old installers", detail: "Setup files in Downloads older than two weeks. They go to the Trash.",
                     kind: .personal, items: sized(installers, min: 0), selected: true),
        ]
    }

    static func children(_ url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])) ?? []
    }

    static func sized(_ urls: [URL], min: Int64) -> [Item] {
        urls.map { Item(url: $0, bytes: size(of: $0)) }
            .filter { $0.bytes > 0 && $0.bytes >= min }
            .sorted { $0.bytes > $1.bytes }
    }

    /// Size on disk. A symbolic link counts as zero, so a link pointing elsewhere
    /// never makes a folder look bigger than what clearing it would actually free.
    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let top = try? url.resourceValues(forKeys: keys) else { return 0 }
        if top.isSymbolicLink == true { return 0 }
        if top.isDirectory != true { return Int64(top.totalFileAllocatedSize ?? top.fileAllocatedSize ?? 0) }

        var total: Int64 = 0
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys),
                                                    options: [], errorHandler: { _, _ in true })
        while let file = walker?.nextObject() as? URL {
            guard let v = try? file.resourceValues(forKeys: keys), v.isRegularFile == true, v.isSymbolicLink != true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func disk(home: URL = Scanner.home) -> (free: Int64, total: Int64) {
        let v = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        return (v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeTotalCapacity ?? 0))
    }
}

/// The only places Roomy may ever remove anything from. Checked again right before
/// every removal, so a bug in the scanner cannot reach the person's own files.
enum Guard {
    static let insideRoots = ["Library/Caches", "Library/Developer/Xcode/DerivedData",
                              "Library/Developer/CoreSimulator/Caches", "Downloads"]
    static let wholeDirs = [".npm/_cacache", ".gradle/caches"]

    /// Folders that live in Caches but are not caches: deleting them loses something
    /// that does not come back by itself. Found on a real Mac on 2 Dec 2026.
    static let notReallyCaches: Set<String> = [
        "ms-playwright",       // Playwright's browsers, gone until reinstalled
        "com.spotify.client",  // Spotify's downloaded offline music
        "pypoetry",            // Poetry's Python environments
        "puppeteer",           // Puppeteer's browsers
        "Cypress",             // Cypress's test runner
    ]

    static func isAppleCache(_ url: URL) -> Bool {
        url.lastPathComponent.hasPrefix("com.apple.") || notReallyCaches.contains(url.lastPathComponent)
    }

    static func isAllowed(_ url: URL, kind: Kind, home: URL = Scanner.home) -> Bool {
        let path = url.standardizedFileURL.path
        let base = home.standardizedFileURL.path
        if path.contains("/../") { return false }

        if kind == .personal {
            // Personal files: only top-level installers in Downloads, and only to the Trash.
            let downloads = base + "/Downloads/"
            return path.hasPrefix(downloads)
                && !path.dropFirst(downloads.count).contains("/")
                && Scanner.installerExtensions.contains(url.pathExtension.lowercased())
        }

        if wholeDirs.contains(where: { path == base + "/" + $0 }) { return true }
        for root in insideRoots where root != "Downloads" {
            let prefix = base + "/" + root + "/"
            if path.hasPrefix(prefix) && path.count > prefix.count {
                return !(root == "Library/Caches" && isAppleCache(url))
            }
        }
        return false
    }
}

struct CleanResult {
    var deleted: Int64 = 0
    var trashed: Int64 = 0
    var skipped = 0
    var trashedURLs: [URL] = []
}

enum Cleaner {
    /// Counts only what was actually removed. A failure counts as skipped and adds no bytes,
    /// so the number the buddy says is never larger than what happened.
    static func clean(_ categories: [Category], home: URL = Scanner.home) -> CleanResult {
        let fm = FileManager.default
        var result = CleanResult()
        for category in categories where category.selected {
            for item in category.items {
                guard Guard.isAllowed(item.url, kind: category.kind, home: home) else { result.skipped += 1; continue }
                do {
                    switch category.kind {
                    case .regenerable:
                        try fm.removeItem(at: item.url)
                        result.deleted += item.bytes
                    case .personal:
                        var landed: NSURL?
                        try fm.trashItem(at: item.url, resultingItemURL: &landed)
                        result.trashed += item.bytes
                        if let landed { result.trashedURLs.append(landed as URL) }
                    }
                } catch {
                    result.skipped += 1
                }
            }
        }
        return result
    }
}

func formatBytes(_ bytes: Int64) -> String {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowedUnits = [.useMB, .useGB]
    return f.string(fromByteCount: bytes)
}
