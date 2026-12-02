# Roomy

A small buddy in the corner of your Mac that makes room on your disk.
It finds caches, build leftovers and old installers, says how much it can clear,
and clears it with one click. Open source, no account, no internet.

## How it stays safe

- Caches and build files are deleted: apps rebuild them.
- Old installers (.dmg, .pkg, .xip, .iso in Downloads, older than two weeks) only go to the Trash.
- Nothing else is touched. `Guard` in `Scanner.swift` checks every path again right before
  removal; the self-test feeds it forged paths and it must refuse them.
- Folders that live in Caches but are not caches stay (Playwright browsers, Spotify offline
  music, Poetry environments): `Guard.notReallyCaches`.
- The number it reports is what was actually removed, never more.

## Run it

```bash
./make-app.sh && open Roomy.app   # builds, runs the self-test, opens the buddy
swift run Roomy --scan            # lists what it would clear, changes nothing
swift run Roomy --selftest        # checks scanner, guard and cleaner on a fake home folder
```

Needs macOS 14 and Swift (Xcode command line tools).

## Next

- Signed download for other people (Developer ID and notarization).
- Larger, older files in Downloads as a "you decide" list, never cleared automatically.
- An optional local model that explains unknown big folders in one sentence.

## License

GPL-3.0. See `LICENSE` and `COPYRIGHT.md` (name, paid versions, contributions).
