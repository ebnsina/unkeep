import Foundation

/// Where to look. Tests point this at a temporary folder.
public struct Environment: Sendable {
  public let home: URL
  /// Prefix for system folders: "/" in real use.
  public let root: URL

  public init(home: URL, root: URL) {
    self.home = home
    self.root = root
  }

  public static let current = Environment(
    home: FileManager.default.homeDirectoryForCurrentUser, root: URL(filePath: "/"))

  public var library: URL { home.appending(path: "Library") }
  public var systemLibrary: URL { root.appending(path: "Library") }
  public var trash: URL { home.appending(path: ".Trash") }

  /// Settings shared by the app and the command-line tool.
  public static var settings: UserDefaults { UserDefaults(suiteName: "com.ebnsina.unkeep.shared")! }
  static let projectFoldersKey = "projectFolders"

  /// Folders searched for projects: the user's choice, else the usual places that exist.
  public var projectFolders: [URL] {
    get {
      if let saved = Self.settings.stringArray(forKey: Self.projectFoldersKey) {
        return saved.map { URL(filePath: $0) }
      }
      return ["Sites", "Works", "Projects", "Developer", "Code", "dev", "src", "repos", "workspace"]
        .map { home.appending(path: $0) }.filter(\.isExistingDirectory)
    }
    nonmutating set {
      Self.settings.set(newValue.map(\.path), forKey: Self.projectFoldersKey)
    }
  }

  /// Without Full Disk Access macOS hides other apps' containers, so scans come back incomplete.
  public static var hasFullDiskAccess: Bool {
    let descriptor = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
    guard descriptor >= 0 else { return false }
    close(descriptor)
    return true
  }
}

extension URL {
  var isExistingDirectory: Bool {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
  }

  /// True for broken symbolic links too, unlike `FileManager.fileExists`.
  var existsOnDisk: Bool {
    var info = stat()
    return lstat(path, &info) == 0
  }

  var modified: Date? {
    var info = stat()
    guard lstat(path, &info) == 0 else { return nil }
    return Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
  }

  /// Names inside a folder; empty when it is missing or unreadable (the Full Disk Access notice covers that).
  var childNames: [String] { (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] }

  func isInside(_ folder: URL) -> Bool { path == folder.path || path.hasPrefix(folder.path + "/") }
}

/// Maps in parallel, keeping order.
func concurrentMap<T: Sendable, R: Sendable>(_ input: [T], _ transform: @Sendable (T) -> R) -> [R] {
  let results = Locked([R?](repeating: nil, count: input.count))
  DispatchQueue.concurrentPerform(iterations: input.count) { index in
    let value = transform(input[index])
    results.withLock { $0[index] = value }
  }
  return results.withLock { $0.map { $0! } }
}

final class Locked<Value>: @unchecked Sendable {
  private var value: Value
  private let lock = NSLock()
  init(_ value: Value) { self.value = value }
  func withLock<R>(_ body: (inout Value) throws -> R) rethrows -> R {
    lock.lock()
    defer { lock.unlock() }
    return try body(&value)
  }
}
