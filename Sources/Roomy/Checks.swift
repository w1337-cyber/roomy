import Foundation

enum Checks {
    /// Lists what would be cleared on this Mac. Reads only.
    static func scanReport() -> Int32 {
        let d = Scanner.disk()
        print("free \(formatBytes(d.free)) of \(formatBytes(d.total))")
        for c in Scanner.scanAll() {
            print("\(c.title): \(formatBytes(c.bytes)) in \(c.items.count) items")
            for i in c.items.prefix(5) { print("   \(formatBytes(i.bytes))  \(i.url.path)") }
        }
        return 0
    }

    static func selftest() -> Int32 {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("roomy-selftest-\(UUID().uuidString)")
        var failures: [String] = []
        func check(_ ok: Bool, _ what: String) { print((ok ? "ok    " : "FAIL  ") + what); if !ok { failures.append(what) } }
        func file(_ path: String, bytes: Int, age days: Double = 0) -> URL {
            let url = home.appendingPathComponent(path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: url.path, contents: Data(repeating: 7, count: bytes))
            if days > 0 { try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-days * 86_400)], ofItemAtPath: url.path) }
            return url
        }
        defer { try? fm.removeItem(at: home) }

        let appCache = file("Library/Caches/com.example.app/blob", bytes: 2_000_000)
        let appleCache = file("Library/Caches/com.apple.Safari/blob", bytes: 2_000_000)
        _ = file("Library/Caches/tiny/blob", bytes: 100)
        let spotify = file("Library/Caches/com.spotify.client/offline", bytes: 2_000_000)
        let playwright = file("Library/Caches/ms-playwright/chromium", bytes: 2_000_000)
        let derived = file("Library/Developer/Xcode/DerivedData/Proj-abc/blob", bytes: 3_000_000)
        let oldDmg = file("Downloads/Old.dmg", bytes: 4096, age: 30)
        let newDmg = file("Downloads/New.dmg", bytes: 4096)
        let oldPhoto = file("Downloads/photo.jpg", bytes: 4096, age: 30)
        let personal = file("Documents/thesis.dmg", bytes: 4096, age: 30)
        let bigOutside = file("Outside/big/blob", bytes: 5_000_000)
        try? fm.createSymbolicLink(at: home.appendingPathComponent("Library/Caches/link-out"),
                                   withDestinationURL: bigOutside.deletingLastPathComponent())

        let cats = Scanner.scanAll(home: home)
        let paths = Set(cats.flatMap { $0.items.map { $0.url.standardizedFileURL.path } })
        func has(_ u: URL) -> Bool { paths.contains(u.standardizedFileURL.path) }
        func hasDir(_ u: URL) -> Bool { paths.contains(u.deletingLastPathComponent().standardizedFileURL.path) }

        check(hasDir(appCache), "finds an app cache")
        check(!hasDir(appleCache), "leaves Apple's own caches alone")
        check(!paths.contains { $0.hasSuffix("/tiny") }, "skips caches under 1 MB")
        check(!hasDir(spotify) && !hasDir(playwright), "keeps Spotify offline music and Playwright browsers")
        check(hasDir(derived), "finds Xcode build files")
        check(has(oldDmg), "finds an old installer")
        check(!has(newDmg), "keeps a new installer")
        check(!has(oldPhoto), "keeps a photo in Downloads")
        check(!paths.contains { $0.hasSuffix("/link-out") }, "a link pointing outside does not count")

        check(!Guard.isAllowed(personal, kind: .personal, home: home), "guard refuses Documents")
        check(!Guard.isAllowed(bigOutside, kind: .regenerable, home: home), "guard refuses a folder outside")
        check(!Guard.isAllowed(home.appendingPathComponent("Library/Caches"), kind: .regenerable, home: home), "guard refuses the Caches folder itself")
        check(!Guard.isAllowed(home.appendingPathComponent("Library/Caches/../../Documents"), kind: .regenerable, home: home), "guard refuses a path that climbs out")
        check(!Guard.isAllowed(oldPhoto, kind: .personal, home: home), "guard refuses a photo")
        check(!Guard.isAllowed(appleCache.deletingLastPathComponent(), kind: .regenerable, home: home), "guard refuses Apple's caches")

        // A forged item outside the allowed places must be skipped, not removed.
        var forged = cats
        if let i = forged.firstIndex(where: { $0.id == "caches" }) {
            forged[i].items.append(Item(url: personal, bytes: 4096))
        }
        let r = Cleaner.clean(forged, home: home)
        check(!fm.fileExists(atPath: appCache.deletingLastPathComponent().path), "clears the app cache")
        check(!fm.fileExists(atPath: derived.deletingLastPathComponent().path), "clears Xcode build files")
        check(fm.fileExists(atPath: appleCache.path), "Apple's cache is still there")
        check(fm.fileExists(atPath: spotify.path) && fm.fileExists(atPath: playwright.path), "Spotify and Playwright are still there")
        check(!Guard.isAllowed(playwright.deletingLastPathComponent(), kind: .regenerable, home: home), "guard refuses Playwright's folder")
        check(fm.fileExists(atPath: personal.path), "the forged personal file is still there")
        check(fm.fileExists(atPath: bigOutside.path), "the folder behind the link is still there")
        check(!fm.fileExists(atPath: oldDmg.path) && r.trashedURLs.count == 1, "the old installer went to the Trash")
        check(r.skipped == 1, "the forged item counts as skipped")
        check(r.deleted >= 5_000_000, "reports what it deleted (\(formatBytes(r.deleted)))")
        // Do not leave test files in the person's real Trash.
        r.trashedURLs.forEach { try? fm.removeItem(at: $0) }

        let gb: Int64 = 1_000_000_000
        check(moodFor(free: 43 * gb, total: 494 * gb) == .happy, "43 GB free is not called tight")
        check(moodFor(free: 10 * gb, total: 494 * gb) == .tight, "10 GB free is called tight")
        check(moodFor(free: 25 * gb, total: 256 * gb) == .okay, "25 GB free is okay")
        check(moodFor(free: 0, total: 0) == .tight, "an unmeasured disk counts as tight")

        print(failures.isEmpty ? "selftest: all passed" : "selftest: \(failures.count) failed")
        return failures.isEmpty ? 0 : 1
    }
}
