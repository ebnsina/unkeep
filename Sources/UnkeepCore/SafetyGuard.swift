import Foundation

/// The last check before anything is removed. A scanner bug must not be able to get past this.
public struct SafetyGuard: Sendable {
  let environment: Environment

  public init(_ environment: Environment = .current) { self.environment = environment }

  /// The real location with links in parent folders resolved. The last part is kept, so links are removed, not followed.
  static func canonical(_ url: URL) -> URL? {
    guard let parent = realpath(url.deletingLastPathComponent().path, nil) else { return nil }
    defer { free(parent) }
    return URL(filePath: String(cString: parent)).appending(path: url.lastPathComponent)
  }

  /// Folders whose own contents may be removed, but never the folders themselves.
  private static let protectedInHome: Set<String> = [
    "Applications", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public",
    ".Trash", ".ssh", ".gnupg", ".aws", ".kube", ".config", ".cache", ".local", ".local/share", ".local/bin",
    ".cargo", ".cargo/bin", ".rustup", ".docker", ".npm", "go", ".zshrc", ".zprofile", ".zshenv", ".gitconfig",
  ]
  private static let privateLibrary: Set<String> = [
    "Keychains", "Mail", "Messages", "Photos", "Calendars", "Contacts", "Mobile Documents", "CloudStorage",
    "Accounts", "IdentityServices", "Biome", "Safari",
  ]
  private static let systemFolders = [
    "Applications", "Library", "Users/Shared", "opt/homebrew/bin", "opt/homebrew/Caskroom",
    "usr/local/bin", "usr/local/Caskroom", "private/var/db/receipts",
  ]

  public func allows(_ url: URL) -> Bool {
    guard let target = Self.canonical(url), let home = Self.real(environment.home),
      let root = Self.real(environment.root)
    else { return false }
    let name = target.lastPathComponent
    guard !name.isEmpty, name != "/", name != ".", name != ".." else { return false }

    if target.isInside(home) {
      let parts = Array(target.pathComponents.dropFirst(home.pathComponents.count))
      guard !parts.isEmpty, !Self.protectedInHome.contains(parts.joined(separator: "/")) else { return false }
      guard parts[0] == "Library" else { return true }
      return parts.count >= 3 && !Self.privateLibrary.contains(parts[1]) && !isApple(name)
    }
    // Each user's temporary area is folders/<xx>/<id>/<C or T>/<item>.
    let temporary = root.appending(path: "private/var/folders")
    if target.isInside(temporary) {
      return target.pathComponents.count >= temporary.pathComponents.count + 4 && !isApple(name)
    }
    let volumes = root.appending(path: "Volumes")
    if target.isInside(volumes) { return target.pathComponents.count >= volumes.pathComponents.count + 3 }
    return Self.systemFolders.contains { folder in
      let base = root.appending(path: folder)
      guard target.isInside(base) else { return false }
      let depth = target.pathComponents.count - base.pathComponents.count
      return depth >= (folder == "Library" ? 2 : 1) && !isApple(name)
    }
  }

  private static func real(_ url: URL) -> URL? {
    guard let path = realpath(url.path, nil) else { return nil }
    defer { free(path) }
    return URL(filePath: String(cString: path))
  }

  /// Apple's own files stay, except developer tools, which can be uninstalled like any app.
  private func isApple(_ name: String) -> Bool {
    let name = name.lowercased()
    return name.hasPrefix("com.apple.") && !name.hasPrefix("com.apple.dt.")
  }
}
