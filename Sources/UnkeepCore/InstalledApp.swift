import CoreServices
import Foundation
import Security

public struct InstalledApp: Identifiable, Hashable, Sendable {
  public let url: URL
  public let name: String
  public let bundleID: String
  public let version: String
  public let teamID: String?
  /// Identifiers of the app itself and the helpers, extensions and services inside it.
  public let identifiers: Set<String>
  public let appGroups: Set<String>
  /// Names its files may use, such as "Visual Studio Code" and "Code".
  public let names: Set<String>
  public let executable: String?
  public let lastUsed: Date?
  public var id: String { url.path }

  public init(
    url: URL, name: String, bundleID: String, version: String = "", teamID: String? = nil,
    identifiers: Set<String> = [], appGroups: Set<String> = [], names: Set<String> = [],
    executable: String? = nil, lastUsed: Date? = nil
  ) {
    self.url = url
    self.name = name
    self.bundleID = bundleID
    self.version = version
    self.teamID = teamID
    self.identifiers = identifiers.union([bundleID])
    self.appGroups = appGroups
    self.names = names.union([name])
    self.executable = executable
    self.lastUsed = lastUsed
  }

  /// Finds "Visual Studio Code" by its name, by "Code", or by "com.microsoft".
  public func matches(_ search: String) -> Bool {
    let search = search.trimmingCharacters(in: .whitespaces)
    return search.isEmpty || names.contains { $0.localizedStandardContains(search) }
      || bundleID.localizedStandardContains(search)
  }

  /// Every removable app in the Applications folders, including one folder deep.
  public static func all(in environment: Environment = .current) -> [InstalledApp] {
    let folders = [environment.root.appending(path: "Applications"), environment.home.appending(path: "Applications")]
    var bundles: [URL] = []
    for folder in folders {
      for name in folder.childNames where !name.hasPrefix(".") {
        let url = folder.appending(path: name)
        if name.hasSuffix(".app") {
          bundles.append(url)
        } else if url.isExistingDirectory {
          bundles += url.childNames.filter { $0.hasSuffix(".app") }.map { url.appending(path: $0) }
        }
      }
    }
    return concurrentMap(bundles.filter { !isPartOfSystem($0) }) { InstalledApp(bundle: $0) }
      .compactMap { $0 }
      .filter { $0.bundleID != "com.ebnsina.unkeep" }  // Can't remove itself while running.
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  private static func isPartOfSystem(_ url: URL) -> Bool {
    var info = stat()
    guard lstat(url.path, &info) == 0 else { return true }
    return info.st_mode & S_IFMT == S_IFLNK || info.st_flags & UInt32(SF_RESTRICTED) != 0
  }

  public init?(bundle url: URL) {
    guard let info = Self.info(of: url), let bundleID = info["CFBundleIdentifier"] as? String, !bundleID.isEmpty
    else { return nil }
    let name = url.deletingPathExtension().lastPathComponent
    let signature = Self.signature(of: url)
    let executable = info["CFBundleExecutable"] as? String
    self.init(
      url: url, name: name, bundleID: bundleID,
      version: info["CFBundleShortVersionString"] as? String ?? "",
      teamID: signature.team, identifiers: Self.embeddedIdentifiers(in: url),
      appGroups: signature.groups,
      names: Set([info["CFBundleName"], info["CFBundleDisplayName"]].compactMap { $0 as? String }),
      executable: executable, lastUsed: Self.lastUsed(url))
  }

  private static func info(of bundle: URL) -> [String: Any]? {
    NSDictionary(contentsOf: bundle.appending(path: "Contents/Info.plist")) as? [String: Any]
  }

  /// Parts bundled by many unrelated apps; their files can't be tied to one app.
  private static let sharedParts = ["org.sparkle-project.", "com.github.", "org.chromium.", "com.apple."]

  private static func embeddedIdentifiers(in app: URL) -> Set<String> {
    var found: Set<String> = []
    let contents = app.appending(path: "Contents")
    let bundleFolders = [
      "Library/LoginItems", "Library/SystemExtensions", "PlugIns", "Extensions", "XPCServices", "Helpers",
      "Frameworks", "MacOS",
    ]
    for folder in bundleFolders.map({ contents.appending(path: $0) }) {
      for name in folder.childNames
      where [".app", ".appex", ".xpc", ".systemextension"].contains(where: name.hasSuffix) {
        if let id = info(of: folder.appending(path: name))?["CFBundleIdentifier"] as? String { found.insert(id) }
      }
    }
    for name in contents.appending(path: "Library/LaunchServices").childNames where name.contains(".") {
      found.insert(name)
    }
    for folder in ["Library/LaunchAgents", "Library/LaunchDaemons"] {
      for name in contents.appending(path: folder).childNames where name.hasSuffix(".plist") {
        found.insert(String(name.dropLast(6)))
      }
    }
    return found.filter { id in id.contains(".") && !sharedParts.contains { id.hasPrefix($0) } }
  }

  private static func signature(of app: URL) -> (team: String?, groups: Set<String>) {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return (nil, []) }
    var result: CFDictionary?
    let flags = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSRequirementInformation)
    guard SecCodeCopySigningInformation(code, flags, &result) == errSecSuccess,
      let info = result as? [String: Any]
    else { return (nil, []) }
    let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
    let groups = entitlements?["com.apple.security.application-groups"] as? [String] ?? []
    return (info[kSecCodeInfoTeamIdentifier as String] as? String, Set(groups))
  }

  private static func lastUsed(_ url: URL) -> Date? {
    guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
    return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
  }
}
