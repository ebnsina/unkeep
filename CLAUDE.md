# Unkeep

Native macOS cleaner and uninstaller. Swift 6, SwiftUI, Swift Package Manager, no dependencies, no network.

## Commands

- Test: `swift test`
- Build the app: `./scripts/build-app.sh` (add `--install` for Applications)
- Open on a page: `open dist/Unkeep.app --args -page developer`
- Build the download: `./scripts/release.sh`
- Website screenshots: build with `UNKEEP_CONFIG=debug UNKEEP_PUBLIC=1`, then open with `--args -sample YES -look light -page apps`
- Preview scans on this Mac: `.build/release/UnkeepCLI dev` (read-only without `--clean`)

## Layout

- `UnkeepCore`: scanners return `CleanItem`s. `Remover` is the only code that removes anything, and `SafetyGuard` checks every path first.
- `UnkeepApp` and `UnkeepCLI`: display and selection only, no matching or removal rules.
- `site/`: the website, modeled on `~/Sites/nursi/site`. Its numbers are measured; keep it, `llms.txt` and the FAQ data in step with the app.

## Rules

- Anything uncertain is never preselected and carries a `warning`.
- Files people made or can't rebuild use `.trash`. `.delete` is only for what tools rebuild.
- A matching mistake gets a test in `CoreTests.swift`, using `FakeMac`, before the fix.
- Never run `--clean`, `uninstall` or the app's Clean button on real data while developing. Make a throwaway app.

## Gotchas

- The build folder is case-insensitive, so targets can't be named `Unkeep` and `unkeep`.
- Go's module cache is read-only; `Remover` unlocks it before deleting.
- `SwiftUI.Environment` must be written in full in the app: `Environment` means Unkeep's.
- `.woff2` fonts load only when registered in code, not through Info.plist.
- Icons are SF Symbols, not Hugeicons: built into macOS, so nothing to ship.
- Ad-hoc signing makes macOS forget Full Disk Access after every rebuild.
