import AppKit

/// Finds app caches, logs, old installers, device backups and large files.
public struct GeneralScanner: Sendable {
  let environment: Environment
  let installed: [InstalledApp]

  public init(installed: [InstalledApp], environment: Environment = .current) {
    self.installed = installed
    self.environment = environment
  }

  public func scan() -> [CleanItem] {
    (appCaches() + logs() + installers() + backups() + trash() + largeFiles())
      .measured().filter { $0.size > 0 }.largestFirst()
  }

  func appCaches() -> [CleanItem] {
    let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
    let finder = LeftoverFinder(installed: installed, environment: environment)
    return unlistedCaches(in: environment.library.appending(path: "Caches")).map { url in
      let name = url.lastPathComponent
      let key = name.lowercased()
      let owner = installed.first { app in
        app.identifiers.contains { key == $0.lowercased() || key.hasPrefix($0.lowercased() + ".") }
          || app.names.contains { $0.lowercased() == key }
      }
      // "Caches/Google" holds Chrome's files, so every app from that maker counts.
      let owners = owner.map { [$0] } ?? installed.filter { finder.isMakerFolder(name, of: $0) }
      let isRunning = running.contains(key) || owners.contains { running.contains($0.bundleID.lowercased()) }
      return CleanItem(
        title: owner?.name ?? name, detail: url.path.abbreviatingHome(environment.home), group: "App caches",
        paths: [url], method: .delete, lastUsed: url.modified,
        warning: isRunning ? "In use by an open app. Quit it first" : nil,
        isPreselected: !isRunning && !owners.isEmpty)
    } + unlistedCaches(in: environment.home.appending(path: ".cache")).map { url in
      CleanItem(
        title: url.lastPathComponent, detail: url.path.abbreviatingHome(environment.home),
        group: "Command-line tool caches", paths: [url], method: .delete, lastUsed: url.modified)
    }
  }

  /// Cache folders that aren't Apple's and aren't already listed under Developer.
  private func unlistedCaches(in folder: URL) -> [URL] {
    let listed = DeveloperScanner.caches.flatMap(\.paths).map { environment.home.appending(path: $0) }
    let safety = SafetyGuard(environment)
    return folder.childNames.filter { !$0.hasPrefix(".") && !$0.lowercased().hasPrefix("com.apple.") }
      .map { folder.appending(path: $0) }
      .filter { url in !listed.contains { $0.isInside(url) } && safety.allows(url) }
  }

  private func logs() -> [CleanItem] {
    let folder = environment.library.appending(path: "Logs")
    let paths = folder.childNames.map { folder.appending(path: $0) }.filter(SafetyGuard(environment).allows)
    guard !paths.isEmpty else { return [] }
    return [
      CleanItem(
        title: "Logs and crash reports", detail: "~/Library/Logs", group: "Logs", paths: paths, method: .delete,
        isPreselected: true)
    ]
  }

  private func installers() -> [CleanItem] {
    let folder = environment.home.appending(path: "Downloads")
    return folder.childNames.filter { name in
      ["dmg", "pkg", "xip", "iso", "mpkg"].contains((name as NSString).pathExtension.lowercased())
    }.map { name in
      let url = folder.appending(path: name)
      return CleanItem(
        title: name, detail: "~/Downloads", group: "Installers", paths: [url], method: .trash, lastUsed: url.modified)
    }
  }

  private func backups() -> [CleanItem] {
    let folder = environment.library.appending(path: "Application Support/MobileSync/Backup")
    return folder.childNames.filter { !$0.hasPrefix(".") }.map { name in
      let url = folder.appending(path: name)
      let device = NSDictionary(contentsOf: url.appending(path: "Info.plist"))?["Device Name"] as? String
      return CleanItem(
        title: device ?? name, detail: "iPhone or iPad backup", group: "Device backups", paths: [url], method: .trash,
        lastUsed: url.modified, warning: "This may be your only backup of the device")
    }
  }

  private func trash() -> [CleanItem] {
    let paths = environment.trash.childNames.filter { $0 != ".DS_Store" }.map { environment.trash.appending(path: $0) }
    guard !paths.isEmpty else { return [] }
    return [
      CleanItem(
        title: "Trash", detail: "\(paths.count.formatted()) items", group: "Trash", paths: paths, method: .delete,
        warning: "Can't be undone")
    ]
  }

  // shortcut: only finds files Spotlight indexes; the disk map shows everything else.
  private func largeFiles() -> [CleanItem] {
    let result = Shell.run(["mdfind", "-onlyin", environment.home.path, "kMDItemFSSize > 500000000"])
    return result.output.split(separator: "\n").compactMap { line in
      let url = URL(filePath: String(line))
      guard url.path.hasPrefix(environment.home.path), !url.isInside(environment.library),
        !url.isInside(environment.trash), SafetyGuard(environment).allows(url),
        !url.deletingLastPathComponent().pathComponents.contains(where: { $0.hasPrefix(".") || $0.contains(".app") })
      else { return nil }
      var info = stat()
      guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
      return CleanItem(
        title: url.lastPathComponent,
        detail: url.deletingLastPathComponent().path.abbreviatingHome(environment.home), group: "Large files",
        paths: [url], method: .trash, lastUsed: Date(timeIntervalSince1970: Double(info.st_atimespec.tv_sec)))
    }
  }
}
