import AppKit
import Observation
import UnkeepCore

enum Page: String, CaseIterable, Identifiable {
  case apps, leftovers, developer, general, startup, disk, about
  var id: Self { self }

  var title: String {
    switch self {
    case .apps: "Apps"
    case .leftovers: "Leftovers"
    case .developer: "Developer"
    case .general: "General"
    case .startup: "Startup"
    case .disk: "Disk map"
    case .about: "About"
    }
  }
  var symbol: String {
    switch self {
    case .apps: "square.grid.2x2"
    case .leftovers: "shippingbox"
    case .developer: "hammer"
    case .general: "internaldrive"
    case .startup: "power"
    case .disk: "rectangle.split.2x2"
    case .about: "info.circle"
    }
  }
}

/// Scan results and selection for one cleanup page.
@MainActor @Observable final class CleanupModel {
  enum Phase { case idle, scanning, ready, cleaning }

  let page: Page
  private(set) var phase = Phase.idle
  private(set) var items: [CleanItem] = []
  var selection: Set<CleanItem.ID> = []
  var report: RemovalReport?
  private let scanner: @Sendable () -> [CleanItem]

  init(_ page: Page, scanner: @escaping @Sendable () -> [CleanItem]) {
    self.page = page
    self.scanner = scanner
  }

  var selected: [CleanItem] { items.filter { selection.contains($0.id) } }
  var selectedSize: Int64 { selected.reduce(0) { $0 + $1.size } }
  /// Groups with the most to free come first.
  var groups: [(name: String, items: [CleanItem], size: Int64)] {
    Dictionary(grouping: items, by: \.group)
      .map { ($0.key, $0.value, $0.value.reduce(0) { $0 + $1.size }) }
      .sorted { ($0.0 == StartupScanner.brokenGroup ? .max : $0.2) > ($1.0 == StartupScanner.brokenGroup ? .max : $1.2) }
  }

  func scan() async {
    guard phase == .idle || phase == .ready else { return }
    phase = .scanning
    let scanner = scanner
    items = await Task.detached(priority: .userInitiated) { scanner() }.value
    selection = Set(items.filter(\.isPreselected).map(\.id))
    phase = .ready
  }

  func clean() async {
    let chosen = selected
    guard phase == .ready, !chosen.isEmpty else { return }
    phase = .cleaning
    let result = await Task.detached(priority: .userInitiated) { Remover().remove(chosen) }.value
    items.removeAll { result.removed.contains($0.id) }
    selection.subtract(result.removed)
    report = result
    phase = .ready
  }
}

@MainActor @Observable final class Store {
  /// Reopens where the user left off.
  var page = Page(rawValue: UserDefaults.standard.string(forKey: "page") ?? "") ?? .apps {
    didSet { UserDefaults.standard.set(page.rawValue, forKey: "page") }
  }
  private(set) var apps: [InstalledApp] = []
  private(set) var appSizes: [InstalledApp.ID: Int64] = [:]
  private(set) var isLoadingApps = true
  private(set) var hasFullDiskAccess = Environment.hasFullDiskAccess
  private(set) var freeSpace: Int64 = 0
  private(set) var totalSpace: Int64 = 1

  let cleanups: [Page: CleanupModel]

  private static let scanners: [Page: CleanupModel] = [
    .leftovers: CleanupModel(.leftovers) { OrphanFinder(installed: InstalledApp.all()).scan() },
    .developer: CleanupModel(.developer) { DeveloperScanner().scan() },
    .general: CleanupModel(.general) { GeneralScanner(installed: InstalledApp.all()).scan() },
    .startup: CleanupModel(.startup) { StartupScanner.scan(installed: InstalledApp.all()) },
  ]

  init() {
    #if DEBUG
      if Sample.isOn {
        cleanups = Sample.cleanups
        (freeSpace, totalSpace, hasFullDiskAccess) = (141_500_000_000, 494_380_000_000, true)
        return
      }
    #endif
    cleanups = Self.scanners
    refreshDisk()
  }

  func loadApps() async {
    #if DEBUG
      if Sample.isOn {
        (apps, appSizes, isLoadingApps) = (Sample.apps.map(\.app), Sample.appSizes, false)
        return
      }
    #endif
    let found = await Task.detached(priority: .userInitiated) { InstalledApp.all() }.value
    apps = found
    isLoadingApps = false
    let sizes = await Task.detached(priority: .utility) { DiskScanner.sizes(of: found.map(\.url)) }.value
    appSizes = Dictionary(uniqueKeysWithValues: zip(found.map(\.id), sizes))
  }

  func refreshDisk() {
    #if DEBUG
      if Sample.isOn { return }
    #endif
    hasFullDiskAccess = Environment.hasFullDiskAccess
    let values = try? URL(filePath: NSHomeDirectory()).resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
    ])
    freeSpace = values?.volumeAvailableCapacityForImportantUsage ?? 0
    totalSpace = Int64(values?.volumeTotalCapacity ?? 1)
  }

  /// Space the selected items would free, across finished scans.
  var readyToClean: Int64 { cleanups.values.reduce(0) { $0 + $1.selectedSize } }

  func quickScan() async {
    async let developer: Void? = cleanups[.developer]?.scan()
    async let general: Void? = cleanups[.general]?.scan()
    _ = await (developer, general)
    refreshDisk()
  }

  /// Closing the window isn't enough for macOS to apply new access: the menu bar item keeps Unkeep running.
  static func reopen() {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, error in
      guard app != nil else { return NSLog("Unkeep could not reopen: \(String(describing: error))") }
      Task { @MainActor in NSApp.terminate(nil) }
    }
  }

  /// The setting's name, shared by the menu bar item and the switch on the About page.
  static let menuBarSetting = "showsMenuBarItem"

  static func openPrivacySettings() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
  }
}
