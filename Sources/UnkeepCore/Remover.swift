import AppKit
import OSLog

public struct RemovalReport: Sendable {
  public struct Failure: Identifiable, Hashable, Sendable {
    public let name: String
    public let reason: String
    public var id: String { name + reason }
  }
  public var removed: Set<CleanItem.ID> = []
  public var size: Int64 = 0
  public var failures: [Failure] = []
}

/// The only code that removes anything.
public struct Remover: Sendable {
  let environment: Environment
  private static let log = Logger(subsystem: "com.ebnsina.unkeep", category: "remove")

  public init(_ environment: Environment = .current) { self.environment = environment }

  // MARK: - Uninstall

  /// Quits the app, removes it, then removes its leftovers. Leftovers stay if the app itself can't be removed.
  public func uninstall(_ app: InstalledApp, size: Int64, leftovers: [CleanItem]) -> RemovalReport {
    guard quit(app) else {
      return RemovalReport(failures: [
        .init(name: app.name, reason: "It's still open. Save your work, quit it, then try again.")
      ])
    }
    let bundle = CleanItem(
      title: app.name, detail: app.bundleID, group: "App", paths: [app.url], size: size, method: .trash)
    // System files go in the same step as an app that needs a password, so it is asked for once.
    let first = needsPassword(app.url) ? leftovers.filter { $0.paths.contains(where: needsPassword) } : []
    var report = remove([bundle] + first)
    guard !app.url.existsOnDisk else { return report }
    let rest = remove(leftovers.filter { !first.contains($0) })
    report.removed.formUnion(rest.removed)
    report.size += rest.size
    report.failures += rest.failures
    return report
  }

  /// Asks the app and its helpers to quit, and never forces them: there may be unsaved work.
  private func quit(_ app: InstalledApp) -> Bool {
    let running = app.identifiers.flatMap(NSRunningApplication.runningApplications(withBundleIdentifier:))
      .filter { $0.bundleURL?.isInside(app.url) == true }
    running.forEach { $0.terminate() }
    for _ in 0..<40 {
      if running.allSatisfy({ kill($0.processIdentifier, 0) != 0 }) { return true }
      usleep(200_000)
    }
    return running.isEmpty
  }

  // MARK: - Remove

  public func remove(_ items: [CleanItem]) -> RemovalReport {
    var report = RemovalReport()
    let safety = SafetyGuard(environment)
    var refused: Set<CleanItem.ID> = []
    for item in items {
      for path in item.paths where path.existsOnDisk && !safety.allows(path) {
        Self.log.error("Refused protected path \(path.path, privacy: .public)")
        report.failures.append(.init(name: path.lastPathComponent, reason: "It's protected, so it was left alone."))
        refused.insert(item.id)
      }
    }
    let items = items.filter { !refused.contains($0.id) }

    let passwordPaths = items.flatMap(\.paths).filter { $0.existsOnDisk && needsPassword($0) }
    let passwordError = passwordPaths.isEmpty ? nil : trashWithPassword(passwordPaths)

    for item in items {
      var failed = false
      func fail(_ name: String, _ reason: String) {
        Self.log.error("Could not remove \(name, privacy: .public): \(reason, privacy: .public)")
        report.failures.append(.init(name: name, reason: reason))
        failed = true
      }
      if case .command(let arguments) = item.method {
        let result = Shell.run(arguments, timeout: 600)
        if !result.succeeded {
          Self.log.error("\(arguments.joined(separator: " "), privacy: .public): \(result.error, privacy: .public)")
          fail(item.title, "The tool couldn't finish. Make sure it's running, then try again.")
        }
      }
      for path in item.paths where path.existsOnDisk {
        if passwordPaths.contains(path) {
          fail(path.lastPathComponent, passwordError ?? "macOS didn't allow it.")
          continue
        }
        do {
          try removeAsUser(path, permanently: item.method == .delete)
        } catch {
          Self.log.error("\(path.path, privacy: .public): \(error, privacy: .public)")
          fail(path.lastPathComponent, Self.reason(for: error))
        }
      }
      if !failed {
        report.removed.insert(item.id)
        report.size += item.size
      }
    }
    return report
  }

  private func removeAsUser(_ url: URL, permanently: Bool) throws {
    if url.deletingLastPathComponent().lastPathComponent == "LaunchAgents" {
      // Stops it now; otherwise it keeps running until the next sign-in. Fails harmlessly when not loaded.
      _ = Shell.run(["launchctl", "bootout", "gui/\(getuid())", url.path])
    }
    guard permanently else {
      // Tests use their own home, and must not fill the real Trash.
      if environment.root.path == "/" {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
      } else {
        try FileManager.default.moveItem(at: url, to: trashDestination(for: url))
      }
      return
    }
    do {
      try FileManager.default.removeItem(at: url)
    } catch {
      // Go marks its module cache read-only, which blocks deleting what's inside.
      guard url.isExistingDirectory, !url.isSymbolicLink else { throw error }
      makeFoldersWritable(url)
      try FileManager.default.removeItem(at: url)
    }
  }

  private func makeFoldersWritable(_ url: URL) {
    chmod(url.path, 0o700)
    for name in url.childNames {
      let child = url.appending(path: name)
      var info = stat()
      if lstat(child.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR { makeFoldersWritable(child) }
    }
  }

  // MARK: - Files owned by the system

  func needsPassword(_ url: URL) -> Bool {
    let parent = url.deletingLastPathComponent().path
    if access(parent, W_OK) != 0 { return errno == EACCES }
    // Moving a folder to a new parent also needs write access to the folder itself.
    return url.isExistingDirectory && !url.isSymbolicLink && access(url.path, W_OK) != 0 && errno == EACCES
      && ownerID(of: url) != getuid()
  }

  private func ownerID(of url: URL) -> uid_t {
    var info = stat()
    return lstat(url.path, &info) == 0 ? info.st_uid : 0
  }

  /// Moves files to the Trash as an administrator, after one macOS password prompt. Returns why it failed, if it did.
  private func trashWithPassword(_ urls: [URL]) -> String? {
    let commands = urls.compactMap { url -> String? in
      guard let source = SafetyGuard.canonical(url) else { return nil }
      let path = Shell.quote(source.path)
      let move = "/bin/mv -n \(path) \(Shell.quote(trashDestination(for: url).path)) || exit 1"
      guard source.pathExtension == "plist", source.path.contains("/Library/Launch") else { return move }
      let domain = source.path.contains("LaunchDaemons") ? "system" : "gui/\(getuid())"
      return "/bin/launchctl bootout \(domain) \(path) 2>/dev/null\n\(move)"
    }
    // The script is passed as an argument, so file names never become AppleScript code.
    let result = Shell.run(
      [
        "osascript", "-e", "on run argv", "-e",
        "do shell script (item 1 of argv) with prompt \"Unkeep needs your password to remove files macOS protects.\" with administrator privileges",
        "-e", "end run", commands.joined(separator: "\n"),
      ], timeout: 600)
    if result.succeeded { return nil }
    Self.log.error("Password step failed: \(result.error, privacy: .public)")
    return result.error.contains("-128") ? "You canceled the password prompt." : "macOS didn't allow it."
  }

  private func trashDestination(for url: URL) -> URL {
    let destination = environment.trash.appending(path: url.lastPathComponent)
    guard destination.existsOnDisk else { return destination }
    let name = url.deletingPathExtension().lastPathComponent
    let suffix = url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"
    return environment.trash.appending(path: "\(name) \(UUID().uuidString.prefix(8))\(suffix)")
  }

  private static func reason(for error: Error) -> String {
    var current: NSError? = error as NSError
    while let next = current {
      if next.domain == NSPOSIXErrorDomain, [EPERM, EACCES].contains(Int32(next.code)) {
        return Environment.hasFullDiskAccess
          ? "macOS protects this file." : "Give Unkeep Full Disk Access in System Settings, then try again."
      }
      current = next.userInfo[NSUnderlyingErrorKey] as? NSError
    }
    return error.localizedDescription
  }
}
