import Foundation

/// Finds what an app stored outside its bundle, with the reason each file was matched.
public struct LeftoverFinder: Sendable {
  let environment: Environment
  let installed: [InstalledApp]

  public init(installed: [InstalledApp], environment: Environment = .current) {
    self.installed = installed
    self.environment = environment
  }

  struct Place {
    let folder: URL
    let group: String
    /// Also match folders named after the app. Only where apps name folders that way.
    var byName = false
    /// Whether a name match is safe enough to select.
    var selectsNameMatch = true
    /// Background helpers often carry only the maker's ID: com.docker.socket belongs to com.docker.docker.
    var byMaker = false
    /// macOS's temporary area: many tiny files, shown as one item.
    var isTemporary = false
  }

  enum Match {
    case exact(String)
    case shared(String)
    case name(String)
  }

  public func leftovers(of app: InstalledApp) -> [CleanItem] {
    let others = installed.filter { $0.url != app.url }
    var items: [CleanItem] = []
    var seen: Set<String> = []
    var temporary: [URL] = []

    func add(_ url: URL, group: String, match: Match, selectsNameMatch: Bool = true) {
      guard seen.insert(url.path).inserted, SafetyGuard(environment).allows(url) else { return }
      if url.lastPathComponent == "com.docker.docker", group == "App data" {
        items.append(
          CleanItem(
            title: url.lastPathComponent, detail: "Uses the app's ID", group: group, paths: [url], method: .trash,
            lastUsed: url.modified, warning: "Holds your Docker volumes, such as databases"))
        return
      }
      let (reason, warning, isSelected): (String, String?, Bool) =
        switch match {
        case .exact(let reason): (reason, nil, true)
        case .shared(let reason): (reason, "Another installed app may use this too", false)
        case .name(let reason): (reason, selectsNameMatch ? nil : "Matched by name only. Check it first", selectsNameMatch)
        }
      items.append(
        CleanItem(
          title: url.lastPathComponent, detail: reason, group: group, paths: [url], method: .trash,
          lastUsed: url.modified, warning: warning, isPreselected: isSelected))
    }

    for place in places {
      for name in place.folder.childNames {
        let url = place.folder.appending(path: name)
        if place.isTemporary {
          if case .exact = matchIdentifier(name, app: app, others: others), SafetyGuard(environment).allows(url) {
            temporary.append(url)
          }
        } else if let match = matchIdentifier(name, app: app, others: others) {
          add(url, group: place.group, match: match)
        } else if place.byMaker, let match = matchMaker(name, app: app, others: others) {
          add(url, group: place.group, match: match)
        } else if place.byName, matchesName(name, app: app, others: others) {
          add(url, group: place.group, match: .name("Named after the app"), selectsNameMatch: place.selectsNameMatch)
        } else if place.byName, isMakerFolder(name, of: app) {
          // Such as Application Support/Google/Chrome: only the app's own subfolder.
          for child in url.childNames where matchesNameInMakerFolder(child, app: app, others: others) {
            add(url.appending(path: child), group: place.group, match: .name("The app's folder inside \(name)"))
          }
        }
      }
    }
    if !temporary.isEmpty {
      items.append(
        CleanItem(
          title: "Temporary files", detail: "Use the app's ID", group: "Caches", paths: temporary, method: .trash,
          isPreselected: true))
    }
    for file in launchFiles where seen.contains(file.url.path) == false {
      if let program = file.program, URL(filePath: program).isInside(app.url) {
        add(file.url, group: "Background items", match: .exact("Starts a program inside the app"))
      }
    }
    for (url, reason) in crashReports(of: app) { add(url, group: "Logs", match: .exact(reason)) }
    for url in commandLinks(to: app) { add(url, group: "Commands", match: .exact("Links to a program inside the app")) }
    for url in homebrewRecords(of: app) { add(url, group: "Homebrew", match: .exact("Homebrew's record of the app")) }
    return items.measured().largestFirst()
  }

  // MARK: - Places

  private var places: [Place] {
    let user = environment.library
    let system = environment.systemLibrary
    let home = environment.home
    var places = [
      Place(folder: user.appending(path: "Application Support"), group: "App data", byName: true),
      Place(folder: user.appending(path: "Containers"), group: "App data"),
      Place(folder: user.appending(path: "Group Containers"), group: "App data"),
      Place(folder: user.appending(path: "Application Scripts"), group: "App data"),
      Place(folder: user.appending(path: "WebKit"), group: "App data"),
      Place(folder: user.appending(path: "HTTPStorages"), group: "App data"),
      Place(folder: user.appending(path: "Cookies"), group: "App data"),
      Place(folder: user.appending(path: "Caches"), group: "Caches", byName: true),
      Place(folder: user.appending(path: "Preferences"), group: "Settings"),
      Place(folder: user.appending(path: "Preferences/ByHost"), group: "Settings"),
      Place(folder: user.appending(path: "Saved Application State"), group: "Settings"),
      Place(
        folder: user.appending(
          path: "Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments"),
        group: "Settings"),
      Place(folder: user.appending(path: "Logs"), group: "Logs", byName: true),
      Place(folder: user.appending(path: "LaunchAgents"), group: "Background items", byMaker: true),
      Place(folder: system.appending(path: "LaunchAgents"), group: "Background items", byMaker: true),
      Place(folder: system.appending(path: "LaunchDaemons"), group: "Background items", byMaker: true),
      Place(folder: system.appending(path: "PrivilegedHelperTools"), group: "Background items", byMaker: true),
      Place(folder: system.appending(path: "Application Support"), group: "App data", byName: true),
      Place(folder: system.appending(path: "Caches"), group: "Caches", byName: true),
      Place(folder: system.appending(path: "Preferences"), group: "Settings"),
      Place(folder: system.appending(path: "Logs"), group: "Logs", byName: true),
      Place(folder: environment.root.appending(path: "private/var/db/receipts"), group: "Installer records"),
      Place(
        folder: environment.root.appending(path: "Users/Shared"), group: "App data", byName: true,
        selectsNameMatch: false),
      // Command-line tools share these folders, so a name match isn't proof.
      Place(folder: home, group: "Home folder", byName: true, selectsNameMatch: false),
      Place(folder: home.appending(path: ".config"), group: "Home folder", byName: true, selectsNameMatch: false),
      Place(folder: home.appending(path: ".cache"), group: "Home folder", byName: true, selectsNameMatch: false),
      Place(folder: home.appending(path: ".local/share"), group: "Home folder", byName: true, selectsNameMatch: false),
    ]
    for plugin in [
      "Services", "QuickLook", "Spotlight", "Internet Plug-Ins", "PreferencePanes", "Input Methods", "Screen Savers",
      "Audio/Plug-Ins/Components", "Audio/Plug-Ins/HAL", "Audio/Plug-Ins/VST", "Audio/Plug-Ins/VST3",
    ] {
      for library in [user, system] {
        places.append(Place(folder: library.appending(path: plugin), group: "Plug-ins", byName: true))
      }
    }
    if environment.root.path == "/" {
      for key in [_CS_DARWIN_USER_CACHE_DIR, _CS_DARWIN_USER_TEMP_DIR] {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        if confstr(key, &buffer, buffer.count) > 0 {
          let path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
          places.append(Place(folder: URL(filePath: path), group: "Caches", isTemporary: true))
        }
      }
    }
    return places
  }

  // MARK: - Matching

  /// Matches "com.maker.app", "com.maker.app.plist", "group.com.maker.app" and "TEAMID.com.maker.app".
  /// When another installed app has a longer match, such as Chrome Canary over Chrome, the file is theirs.
  func matchIdentifier(_ name: String, app: InstalledApp, others: [InstalledApp]) -> Match? {
    let ours = Self.matchLength(name, app)
    if ours > 0 {
      let theirs = others.map { Self.matchLength(name, $0) }.max() ?? 0
      if theirs > ours { return nil }
      return theirs == ours ? .shared("Uses the app's ID") : .exact("Uses the app's ID")
    }
    if app.appGroups.contains(name) {
      let isShared = others.contains { $0.appGroups.contains(name) }
      return isShared ? .shared("Shared folder the app declares") : .exact("Shared folder the app declares")
    }
    if let team = app.teamID, name.hasPrefix(team + ".") {
      if others.contains(where: { Self.matchLength(name, $0) > 0 || $0.appGroups.contains(name) }) { return nil }
      let isShared = others.contains { $0.teamID == team }
      return isShared ? .shared("Signed by the same maker") : .exact("Signed by the app's maker")
    }
    return nil
  }

  /// Letter case matters for longer names: "com.google.chrome.for.testing" isn't part of "com.google.Chrome".
  /// It doesn't for the ID alone, because macOS itself writes "com.microsoft.vscode.sfl4".
  private static func matchLength(_ name: String, _ app: InstalledApp) -> Int {
    let name = BundleIdentifier.strippingPrefixes(name)
    let bare = BundleIdentifier.strippingSuffixes(name).lowercased()
    return app.identifiers.map { id in
      bare == id.lowercased() || name.hasPrefix(id + ".") ? id.count : 0
    }.max() ?? 0
  }

  private func matchMaker(_ name: String, app: InstalledApp, others: [InstalledApp]) -> Match? {
    guard let maker = BundleIdentifier.maker(of: app.bundleID), BundleIdentifier.maker(of: name) == maker,
      !others.contains(where: { Self.matchLength(name, $0) > 0 })
    else { return nil }
    let isShared = others.contains { BundleIdentifier.maker(of: $0.bundleID) == maker }
    return isShared ? .shared("From the same maker") : .exact("From the app's maker")
  }

  private func matchesName(_ name: String, app: InstalledApp, others: [InstalledApp]) -> Bool {
    let key = Self.normalized(name)
    guard Self.isDistinctive(key), app.names.contains(where: { Self.normalized($0) == key }) else { return false }
    return !others.contains { $0.names.contains { Self.normalized($0) == key } }
  }

  func isMakerFolder(_ name: String, of app: InstalledApp) -> Bool {
    let parts = app.bundleID.split(separator: ".")
    guard parts.count >= 3, !name.hasPrefix(".") else { return false }
    let maker = Self.normalized(String(parts[1]))
    return maker.count >= 3 && maker != "apple" && Self.normalized(name).hasPrefix(maker)
  }

  private func matchesNameInMakerFolder(_ child: String, app: InstalledApp, others: [InstalledApp]) -> Bool {
    let key = Self.normalized(child)
    guard Self.isDistinctive(key) else { return false }
    return Self.keysInMakerFolder(app).contains(key)
      && !others.contains { Self.keysInMakerFolder($0).contains(key) }
  }

  private static func keysInMakerFolder(_ app: InstalledApp) -> Set<String> {
    let parts = app.bundleID.split(separator: ".").map { normalized(String($0)) }
    var keys = Set(app.names.map(normalized))
    guard parts.count >= 3 else { return keys }
    for key in keys where key.hasPrefix(parts[1]) { keys.insert(String(key.dropFirst(parts[1].count))) }
    keys.insert(parts[parts.count - 1])
    return keys
  }

  static func normalized(_ name: String) -> String {
    let name = name.hasSuffix(".localized") ? String(name.dropLast(10)) : name
    return String(name.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains))
  }

  private static let commonNames: Set<String> = [
    "app", "apps", "desktop", "mac", "macos", "osx", "client", "helper", "electron", "launcher", "updater", "main",
    "cache", "caches", "data", "logs", "config", "shared", "library", "documents", "downloads", "music", "movies",
    "pictures", "public", "applications", "ssh", "git", "npm", "cargo", "local", "trash", "sites", "works",
  ]
  private static func isDistinctive(_ key: String) -> Bool { key.count >= 3 && !commonNames.contains(key) }

  // MARK: - Other evidence

  private var launchFiles: [LaunchFile] { LaunchFile.all(in: environment) }

  private func crashReports(of app: InstalledApp) -> [(URL, String)] {
    guard let executable = app.executable, Self.isDistinctive(Self.normalized(executable)) else { return [] }
    let folders = [
      environment.library.appending(path: "Logs/DiagnosticReports"),
      environment.library.appending(path: "Application Support/CrashReporter"),
      environment.systemLibrary.appending(path: "Logs/DiagnosticReports"),
    ]
    return folders.flatMap { folder in
      folder.childNames.filter { name in
        // "Slack-2026-01-02.ips" or "Slack_1A2B.plist", but not "Slack Helper-2026.ips".
        guard name.hasPrefix(executable) else { return false }
        let rest = name.dropFirst(executable.count)
        return (rest.first == "-" || rest.first == "_") && rest.dropFirst().first?.isHexDigit == true
      }.map { (folder.appending(path: $0), "Crash report from the app") }
    }
  }

  private func commandLinks(to app: InstalledApp) -> [URL] {
    ["opt/homebrew/bin", "usr/local/bin"].flatMap { path in
      let folder = environment.root.appending(path: path)
      return folder.childNames.map { folder.appending(path: $0) }.filter { link in
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) else { return false }
        return target.hasPrefix(app.url.path + "/")
      }
    }
  }

  private func homebrewRecords(of app: InstalledApp) -> [URL] {
    ["opt/homebrew/Caskroom", "usr/local/Caskroom"].flatMap { path in
      let folder = environment.root.appending(path: path)
      return folder.childNames.map { folder.appending(path: $0) }.filter { cask in
        cask.childNames.contains { version in
          cask.appending(path: version).appending(path: app.url.lastPathComponent).existsOnDisk
        }
      }
    }
  }
}

enum BundleIdentifier {
  /// "group.com.maker.app" and "AB12CD34EF.com.maker.app" both become "com.maker.app".
  static func strippingPrefixes(_ name: String) -> String {
    var name = Substring(name)
    if let team = teamPrefix(String(name)) { name = name.dropFirst(team.count + 1) }
    for prefix in ["group.", "groups."] where name.hasPrefix(prefix) { name = name.dropFirst(prefix.count) }
    return String(name)
  }

  private static let suffixes = [
    ".plist.lockfile", ".plist", ".savedstate", ".binarycookies", ".binarycookies_tmp", ".shipit", ".sfl2", ".sfl3",
    ".sfl4",
  ]

  static func strippingSuffixes(_ name: String) -> String {
    var name = name
    for suffix in suffixes where name.lowercased().hasSuffix(suffix) { name = String(name.dropLast(suffix.count)) }
    return name
  }

  /// Hosting sites whose IDs say nothing about who made an app.
  private static let sharedMakers: Set<String> = ["com.github", "io.github", "com.gitlab", "com.example", "com.apple"]

  /// "com.docker" for "com.docker.docker".
  static func maker(of id: String) -> String? {
    let parts = id.lowercased().split(separator: ".")
    guard parts.count >= 3 else { return nil }
    let maker = parts.prefix(2).joined(separator: ".")
    return sharedMakers.contains(maker) ? nil : maker
  }

  static func teamPrefix(_ name: String) -> String? {
    guard let dot = name.firstIndex(of: ".") else { return nil }
    let team = name[..<dot]
    guard team.count == 10, team.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { return nil }
    return String(team)
  }
}
