# Unkeep

A fast, native Mac app that frees disk space and uninstalls apps completely. Made for developers.

Deleting an app from the Applications folder leaves its data, caches, settings and background helpers behind. Unkeep finds them, shows why each one matched, and removes them with the app.

## Features

- **Apps:** uninstall an app with its data, caches, settings, background items, plug-ins, crash reports, command links and Homebrew record.
- **Leftovers:** files from apps you deleted earlier.
- **Developer:** `node_modules`, Rust `target` and other build folders, plus npm, pnpm, Bun, Cargo, Go, Homebrew, Xcode, simulator and Docker data. Projects untouched for 30 days are selected for you.
- **General:** app caches, logs, old installers, device backups and large files.
- **Startup:** programs that start on their own, with broken ones first.
- **Disk map:** what takes up space, folder by folder.
- **Menu bar and command line:** free space at a glance (hide it on the About page), and every scan from the terminal.

No account, no telemetry, no network connections.

### How it stays safe

- You see everything before it is removed, and anything uncertain is left unselected.
- Apps, leftovers and your own files go to the Trash. Only files that tools rebuild are deleted permanently.
- Docker volumes are never offered for cleanup, and are left unselected when you uninstall Docker.
- One final check blocks system files, personal folders, keychains, mail and photos.

## Getting started

Requires macOS 15 or later and Xcode 16 or later.

```sh
./scripts/build-app.sh --install
```

This installs Unkeep in Applications and links the `unkeep` command into `~/.local/bin`. Then turn on **Full Disk Access** for Unkeep in System Settings > Privacy & Security (add it with **+** if it isn't listed), then quit and reopen it. Without it, macOS hides other apps' files.

Builds are signed for your Mac only, so macOS asks for that access again after each rebuild. To avoid that, set `UNKEEP_SIGN_IDENTITY` to the name of a code-signing certificate.

## Usage

```sh
unkeep uninstall "Visual Studio Code"   # preview, then ask
unkeep dev                              # preview developer files
unkeep dev --clean                      # remove the selected ones after asking
unkeep leftovers
unkeep disk ~/Library
```

Run `unkeep --help` for everything.

## Development

```sh
swift test
./scripts/build-app.sh && open dist/Unkeep.app
```

- `Sources/UnkeepCore`: scanning, matching and removal
- `Sources/UnkeepApp`: the SwiftUI app
- `Sources/UnkeepCLI`: the command-line tool
- `site`: the website, plain HTML and CSS. Preview it with `python3 -m http.server -d site`

## Release

`./scripts/release.sh` tests, then builds `dist/Unkeep.dmg` for Apple silicon and Intel. Attach it to a GitHub release; the website's Download button points to the latest one. Pushing changes in `site` to `main` publishes the website with GitHub Pages.

The Timeless Sans font is licensed and not in the repository. Without it, the app uses the system font.

## License

[MIT](LICENSE). The bundled fonts keep their own license, the SIL Open Font License, included beside them.
