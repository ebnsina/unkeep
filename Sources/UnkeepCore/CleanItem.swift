import Foundation

/// One thing the user can choose to remove. Every scanner returns these and only `Remover` acts on them.
public struct CleanItem: Identifiable, Hashable, Sendable {
  public enum Method: Hashable, Sendable {
    /// Recoverable: moved to the Trash.
    case trash
    /// Permanent: for files that a tool or app rebuilds.
    case delete
    /// Cleaned by the owning tool, such as `docker builder prune`.
    case command([String])
  }

  public let id: String
  public let title: String
  public let detail: String
  public let group: String
  public let paths: [URL]
  public var size: Int64
  public let method: Method
  public let lastUsed: Date?
  public let warning: String?
  public let isPreselected: Bool

  public init(
    title: String, detail: String, group: String, paths: [URL] = [], size: Int64 = 0,
    method: Method, lastUsed: Date? = nil, warning: String? = nil, isPreselected: Bool = false
  ) {
    self.id = "\(group)|\(title)|\(paths.first?.path ?? "\(method)")"
    self.title = title
    self.detail = detail
    self.group = group
    self.paths = paths
    self.size = size
    self.method = method
    self.lastUsed = lastUsed
    self.warning = warning
    self.isPreselected = isPreselected
  }
}

extension [CleanItem] {
  /// Measures every item in one parallel pass. Items cleaned by a command keep the size their tool reported.
  func measured() -> [CleanItem] {
    let sizes = DiskScanner.sizes(of: flatMap(\.paths))
    var next = 0
    return map { item in
      guard !item.paths.isEmpty else { return item }
      var item = item
      item.size = sizes[next..<(next + item.paths.count)].reduce(0, +)
      next += item.paths.count
      return item
    }
  }

  func largestFirst() -> [CleanItem] { sorted { $0.size > $1.size } }
}
