import AppKit

/// Finds files left by apps that are already gone, grouped by app.
public struct OrphanFinder: Sendable {
  let environment: Environment
  let installed: [InstalledApp]
  /// Apps kept outside the Applications folders. Tests replace it.
  let isKnownElsewhere: @Sendable (String) -> Bool

  public init(
    installed: [InstalledApp], environment: Environment = .current,
    isKnownElsewhere: @escaping @Sendable (String) -> Bool = {
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
    }
  ) {
    self.installed = installed
    self.environment = environment
    self.isKnownElsewhere = isKnownElsewhere
  }

  private static let userFolders = [
    "Containers", "Group Containers", "Application Scripts", "Application Support", "Caches", "Preferences",
    "Preferences/ByHost", "Saved Application State", "HTTPStorages", "WebKit", "Cookies", "Logs",
  ]
  /// Code libraries and system tools that write files under their own ID inside many apps.
  private static let ignored = [
    "com.apple", "org.swift", "org.webkit", "org.cups", "com.segment", "com.launchdarkly", "com.firebase",
    "com.crashlytics", "com.plausiblelabs", "com.bugsnag", "com.qtproject", "org.chromium", "org.sparkle-project",
    "is.workflow", "homebrew.mxcl", "com.github.electron", "com.electron", "com.ebnsina.unkeep",
  ]
  /// Folders command-line tools write to as well, so they don't prove there was an app.
  private static let usedByTools: Set<String> = ["Application Support", "Caches", "Logs"]

  public func scan() -> [CleanItem] {
    var found: [String: (id: String, paths: [URL])] = [:]
    func add(_ id: String, _ url: URL) {
      let key = id.lowercased().split(separator: ".").prefix(3).joined(separator: ".")
      found[key, default: (id, [])].paths.append(url)
      if id.count < found[key]!.id.count { found[key]!.id = id }
    }

    for folder in Self.userFolders.map({ environment.library.appending(path: $0) }) {
      for name in folder.childNames {
        if let id = Self.identifier(in: name), !isInstalled(id, team: BundleIdentifier.teamPrefix(name)) {
          add(id, folder.appending(path: name))
        }
      }
    }
    let launchFiles = LaunchFile.all(in: environment)
    let helperFolder = environment.systemLibrary.appending(path: "PrivilegedHelperTools")
    for name in helperFolder.childNames {
      guard let id = Self.identifier(in: name), !isInstalled(id, team: nil), !hasSameMaker(id) else { continue }
      let helper = helperFolder.appending(path: name)
      add(id, helper)
      for file in launchFiles where file.program == helper.path || file.url.lastPathComponent == name + ".plist" {
        add(id, file.url)
      }
    }
    for file in launchFiles where file.isBroken {
      if let id = Self.identifier(in: file.url.lastPathComponent), !isInstalled(id, team: nil) { add(id, file.url) }
    }

    let safety = SafetyGuard(environment)
    return found.values.compactMap { orphan -> CleanItem? in
      let paths = Set(orphan.paths).filter(safety.allows).sorted { $0.path < $1.path }
      guard !paths.isEmpty else { return nil }
      let isCertain = paths.contains { !Self.usedByTools.contains($0.deletingLastPathComponent().lastPathComponent) }
      return CleanItem(
        title: Self.title(for: orphan.id), detail: orphan.id, group: isCertain ? "Deleted apps" : "Not certain", paths: paths, method: .trash,
        lastUsed: paths.compactMap(\.modified).max(),
        warning: !isCertain
          ? "May belong to a command-line tool you still use"
          : hasSameMaker(orphan.id) ? "You have another app from this maker" : nil)
    }.measured().largestFirst()
  }

  /// The app ID in a file name, or nil when the name isn't clearly one.
  static func identifier(in name: String) -> String? {
    let id = BundleIdentifier.strippingSuffixes(BundleIdentifier.strippingPrefixes(name))
    let parts = id.split(separator: ".", omittingEmptySubsequences: false)
    let minimum = BundleIdentifier.teamPrefix(name) == nil ? 3 : 2
    guard parts.count >= minimum, parts.allSatisfy({ !$0.isEmpty }), let first = parts.first,
      (2...5).contains(first.count), first.allSatisfy({ $0.isASCII && $0.isLowercase })
    else { return nil }
    guard id.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || ".-_".unicodeScalars.contains($0) })
    else { return nil }
    let lowered = id.lowercased()
    return ignored.contains { lowered == $0 || lowered.hasPrefix($0 + ".") } ? nil : id
  }

  private func isInstalled(_ id: String, team: String?) -> Bool {
    let id = id.lowercased()
    for app in installed {
      if let team, app.teamID == team { return true }
      for known in app.identifiers.map({ $0.lowercased() }) {
        if id == known || id.hasPrefix(known + ".") || known.hasPrefix(id + ".") { return true }
      }
    }
    // Checks every parent too: "com.maker.app.widget" belongs to "com.maker.app".
    var parts = id.split(separator: ".")
    while parts.count >= 2 {
      if isKnownElsewhere(parts.joined(separator: ".")) { return true }
      parts.removeLast()
    }
    return false
  }

  private func hasSameMaker(_ id: String) -> Bool {
    guard let maker = BundleIdentifier.maker(of: id) else { return false }
    return installed.contains { BundleIdentifier.maker(of: $0.bundleID) == maker }
  }

  private static func title(for id: String) -> String {
    let parts = id.split(separator: ".").map(String.init)
    let common: Set<String> = ["macos", "mac", "osx", "desktop", "app", "client", "task", "site", "helper"]
    let pick = parts.count > 2 && !common.contains(parts[2].lowercased()) ? parts[2] : parts[1]
    return pick.prefix(1).uppercased() + pick.dropFirst()
  }
}
