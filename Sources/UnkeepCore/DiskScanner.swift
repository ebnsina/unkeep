import Darwin
import Foundation

/// Measures folders with `getattrlistbulk`, which returns names and sizes for many files per system call.
public enum DiskScanner {
  private struct Job {
    let path: String
    let root: Int
  }

  private struct HardLink: Hashable {
    let root: Int
    let file: UInt64
  }

  /// Keeps scans from downloading iCloud and other cloud files that aren't on this Mac.
  private static let skipCloudDownloads: Void = {
    _ = setiopolicy_np(
      IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
      IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
  }()

  public static func size(of url: URL) -> Int64 { sizes(of: [url])[0] }

  /// Space used on disk by each path, measured together by one pool of threads.
  // shortcut: APFS clones count in full, so pnpm folders can free less than shown; use ATTR_CMNEXT_PRIVATESIZE if it matters.
  public static func sizes(of urls: [URL]) -> [Int64] {
    _ = skipCloudDownloads
    var totals = [Int64](repeating: 0, count: urls.count)
    var jobs: [Job] = []
    var devices: [dev_t] = []
    for (index, url) in urls.enumerated() {
      var info = stat()
      let found = lstat(url.path, &info) == 0
      devices.append(info.st_dev)
      guard found else { continue }
      if info.st_mode & S_IFMT == S_IFDIR {
        jobs.append(Job(path: url.path, root: index))
      } else {
        totals[index] = Int64(info.st_blocks) * 512
      }
    }
    guard !jobs.isEmpty else { return totals }

    let queue = WorkQueue(jobs)
    let links = Locked(Set<HardLink>())
    let merged = Locked(totals)
    let rootDevices = devices
    DispatchQueue.concurrentPerform(iterations: ProcessInfo.processInfo.activeProcessorCount) { _ in
      var local = [Int64](repeating: 0, count: rootDevices.count)
      let buffer = UnsafeMutableRawPointer.allocate(byteCount: 256 * 1024, alignment: 8)
      defer { buffer.deallocate() }
      while let job = queue.next() {
        var folders: [Job] = []
        readDirectory(job.path, buffer: buffer, size: 256 * 1024) { entry in
          guard entry.device == rootDevices[job.root] else { return }
          if entry.isDirectory {
            folders.append(Job(path: job.path + "/" + String(cString: entry.name), root: job.root))
          } else if entry.linkCount > 1 {
            let link = HardLink(root: job.root, file: entry.file)
            if links.withLock({ $0.insert(link).inserted }) { local[job.root] += entry.size }
          } else {
            local[job.root] += entry.size
          }
        }
        queue.finish(adding: folders)
      }
      merged.withLock { for index in $0.indices { $0[index] += local[index] } }
    }
    return merged.withLock { $0 }
  }

  private struct Entry {
    let name: UnsafePointer<CChar>
    let device: dev_t
    let isDirectory: Bool
    let file: UInt64
    let linkCount: UInt32
    let size: Int64
  }

  private static func readDirectory(
    _ path: String, buffer: UnsafeMutableRawPointer, size: Int, visit: (Entry) -> Void
  ) {
    let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
    guard descriptor >= 0 else { return }
    defer { close(descriptor) }

    var request = attrlist()
    request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    request.commonattr =
      attrgroup_t(bitPattern: Int32(truncatingIfNeeded: UInt32(ATTR_CMN_RETURNED_ATTRS)))
      | attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_DEVID) | attrgroup_t(ATTR_CMN_OBJTYPE)
      | attrgroup_t(ATTR_CMN_FILEID) | attrgroup_t(ATTR_CMN_ERROR)
    request.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT) | attrgroup_t(ATTR_FILE_ALLOCSIZE)

    while true {
      let count = getattrlistbulk(descriptor, &request, buffer, size, 0)
      guard count > 0 else { return }
      var record = UnsafeRawPointer(buffer)
      for _ in 0..<count {
        let length = Int(record.loadUnaligned(as: UInt32.self))
        defer { record += length }
        var field = record + 4
        let returned = field.loadUnaligned(as: attribute_set_t.self)
        field += MemoryLayout<attribute_set_t>.size

        // Fields are packed in this fixed order, and only those the file system returned are present.
        func take<T>(_ type: T.Type, if isPresent: Bool) -> T? {
          guard isPresent else { return nil }
          defer { field += MemoryLayout<T>.size }
          return field.loadUnaligned(as: type)
        }
        let error = take(UInt32.self, if: returned.commonattr & attrgroup_t(ATTR_CMN_ERROR) != 0)
        guard error ?? 0 == 0, returned.commonattr & attrgroup_t(ATTR_CMN_NAME) != 0 else { continue }
        let reference = field.loadUnaligned(as: attrreference_t.self)
        let name = (field + Int(reference.attr_dataoffset)).assumingMemoryBound(to: CChar.self)
        field += MemoryLayout<attrreference_t>.size
        let device = take(dev_t.self, if: returned.commonattr & attrgroup_t(ATTR_CMN_DEVID) != 0)
        let type = take(UInt32.self, if: returned.commonattr & attrgroup_t(ATTR_CMN_OBJTYPE) != 0)
        let file = take(UInt64.self, if: returned.commonattr & attrgroup_t(ATTR_CMN_FILEID) != 0)
        let links = take(UInt32.self, if: returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0)
        let bytes = take(Int64.self, if: returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0)
        visit(
          Entry(
            name: name, device: device ?? 0, isDirectory: type == VDIR.rawValue,
            file: file ?? 0, linkCount: links ?? 1, size: bytes ?? 0))
      }
    }
  }

  /// Folders still to read. Workers wait while others may add more, and stop when none can.
  private final class WorkQueue: @unchecked Sendable {
    private var jobs: [Job]
    private var active = 0
    private let condition = NSCondition()

    init(_ jobs: [Job]) { self.jobs = jobs }

    func next() -> Job? {
      condition.lock()
      defer { condition.unlock() }
      while jobs.isEmpty {
        if active == 0 { return nil }
        condition.wait()
      }
      active += 1
      return jobs.removeLast()
    }

    func finish(adding new: [Job]) {
      condition.lock()
      jobs.append(contentsOf: new)
      active -= 1
      if new.count > 1 || (active == 0 && jobs.isEmpty) {
        condition.broadcast()
      } else if new.count == 1 {
        condition.signal()
      }
      condition.unlock()
    }
  }
}

/// One entry of a folder in the disk map.
public struct DiskEntry: Identifiable, Hashable, Sendable {
  public let url: URL
  public let size: Int64
  public let isFolder: Bool
  public var id: String { url.path }
  public var name: String { url.lastPathComponent }

  public init(url: URL, size: Int64, isFolder: Bool) {
    self.url = url
    self.size = size
    self.isFolder = isFolder
  }

  /// The folder's contents, largest first.
  public static func contents(of folder: URL) throws -> [DiskEntry] {
    let urls = try FileManager.default.contentsOfDirectory(atPath: folder.path)
      .map { folder.appending(path: $0) }
    return zip(urls, DiskScanner.sizes(of: urls)).map { url, size in
      let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
      return DiskEntry(
        url: url, size: size, isFolder: values?.isDirectory == true && values?.isPackage != true)
    }.sorted { $0.size > $1.size }
  }
}
