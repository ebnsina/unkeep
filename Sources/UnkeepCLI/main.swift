import Foundation
import UnkeepCore

let usage = """
  Unkeep frees disk space and uninstalls apps completely.

  USAGE
    unkeep apps                     List installed apps
    unkeep uninstall <app>          Remove an app and everything it left behind
    unkeep leftovers                Files from apps you already deleted
    unkeep dev                      Build folders, package caches and Docker
    unkeep general                  App caches, logs, installers and large files
    unkeep startup                  Background items
    unkeep disk [folder]            What takes up space in a folder

  OPTIONS
    --clean     Remove the selected items (marked ●) after asking
    --all       Select every item, including ones that need a check
    --yes       Don't ask first
  """

func exit(with message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}

func bytes(_ size: Int64) -> String {
  let text = size.formatted(.byteCount(style: .file))
  return String(repeating: " ", count: max(0, 10 - text.count)) + text
}

func show(_ items: [CleanItem], selected: Set<CleanItem.ID>) {
  for (group, members) in Dictionary(grouping: items, by: \.group).sorted(by: { $0.key < $1.key }) {
    print("\n\(group)")
    for item in members {
      print("  \(selected.contains(item.id) ? "●" : "○") \(bytes(item.size))  \(item.title)  · \(item.detail)")
      if let warning = item.warning { print("                 ! \(warning)") }
    }
  }
}

func confirm(_ question: String) -> Bool {
  if options.contains("--yes") { return true }
  print("\n\(question) [y/N] ", terminator: "")
  return readLine()?.lowercased() == "y"
}

func finish(_ report: RemovalReport) -> Never {
  print("\nRemoved \(report.removed.count) items, up to \(bytes(report.size).trimmingCharacters(in: .whitespaces)).")
  for failure in report.failures { print("  Not removed: \(failure.name). \(failure.reason)") }
  exit(report.failures.isEmpty ? 0 : 1)
}

func review(_ items: [CleanItem]) {
  guard !items.isEmpty else { return print("Nothing to clean.") }
  let selected = items.filter { options.contains("--all") || $0.isPreselected }
  show(items, selected: Set(selected.map(\.id)))
  let total = bytes(selected.reduce(0) { $0 + $1.size }).trimmingCharacters(in: .whitespaces)
  print("\n\(items.count) items found, \(selected.count) selected (\(total)).")
  guard options.contains("--clean"), !selected.isEmpty else { return }
  let permanent = selected.filter { $0.method != .trash }.count
  guard confirm("Remove \(selected.count) items? \(permanent) are deleted permanently, the rest go to the Trash.")
  else { return print("Nothing was removed.") }
  finish(Remover().remove(selected))
}

func uninstall(_ name: String) {
  let installed = InstalledApp.all()
  let matches = installed.filter {
    $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame || $0.bundleID.lowercased() == name.lowercased()
  }
  guard let app = matches.first else { exit(with: "No app called \"\(name)\". Run `unkeep apps` to see the names.") }
  guard matches.count == 1 else { exit(with: "More than one app matches. Use its ID from `unkeep apps`.") }
  let size = DiskScanner.size(of: app.url)
  let leftovers = LeftoverFinder(installed: installed).leftovers(of: app)
  let selected = leftovers.filter { options.contains("--all") || $0.isPreselected }
  print("\(app.name) \(app.version)  \(bytes(size))  \(app.url.path)")
  show(leftovers, selected: Set(selected.map(\.id)))
  guard confirm("Move \(app.name) and \(selected.count) leftovers to the Trash?")
  else { return print("Nothing was removed.") }
  finish(Remover().uninstall(app, size: size, leftovers: selected))
}

let arguments = Array(CommandLine.arguments.dropFirst())
let options = Set(arguments.filter { $0.hasPrefix("-") })
let words = arguments.filter { !$0.hasPrefix("-") }

if options.contains("--help") || options.contains("-h") || words.isEmpty {
  print(usage)
  exit(0)
}
if let unknown = options.subtracting(["--clean", "--all", "--yes"]).first {
  exit(with: "Unknown option \(unknown).\n\n\(usage)")
}
if !Environment.hasFullDiskAccess {
  FileHandle.standardError.write(
    Data("Results are incomplete: give your terminal Full Disk Access in System Settings > Privacy & Security.\n".utf8))
}

switch words[0] {
case "apps":
  let apps = InstalledApp.all()
  for (app, size) in zip(apps, DiskScanner.sizes(of: apps.map(\.url))).sorted(by: { $0.1 > $1.1 }) {
    print("\(bytes(size))  \(app.name)  · \(app.bundleID)")
  }
case "uninstall":
  guard words.count > 1 else { exit(with: "Which app? Try `unkeep uninstall Slack`.") }
  uninstall(words.dropFirst().joined(separator: " "))
case "leftovers": review(OrphanFinder(installed: InstalledApp.all()).scan())
case "dev": review(DeveloperScanner().scan())
case "general": review(GeneralScanner(installed: InstalledApp.all()).scan())
case "startup": review(StartupScanner.scan(installed: InstalledApp.all()))
case "disk":
  let folder = URL(filePath: words.count > 1 ? words[1] : ".").standardizedFileURL
  do {
    for entry in try DiskEntry.contents(of: folder).prefix(40) {
      print("\(bytes(entry.size))  \(entry.name)\(entry.isFolder ? "/" : "")")
    }
  } catch { exit(with: "Can't open \(folder.path). Check that it exists and you can read it.") }
default: exit(with: "Unknown command \"\(words[0])\".\n\n\(usage)")
}
