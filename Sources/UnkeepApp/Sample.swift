#if DEBUG
  import AppKit
  import UnkeepCore

  /// Made-up data for the website's screenshots: open the debug app with `-sample YES`. Never in release builds.
  @MainActor enum Sample {
    static let isOn = UserDefaults.standard.bool(forKey: "sample")

    /// `-look light` or `-look dark`
    static func applyAppearance() {
      guard let look = UserDefaults.standard.string(forKey: "look") else { return }
      NSApplication.shared.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua)
    }

    private static let home = "/Users/sam/"
    private nonisolated static func daysAgo(_ days: Double) -> Date { .now.addingTimeInterval(-days * 86_400) }

    static let apps: [(app: InstalledApp, size: Int64)] = [
      ("Docker", "com.docker.docker", "4.103.0", 2_340, 0.3), ("Google Chrome", "com.google.Chrome", "159.0.8154.107", 1_590, 0.1),
      ("Visual Studio Code", "com.microsoft.VSCode", "1.151.0", 1_540, 0.2), ("Termius", "com.termius-dmg.mac", "9.31.0", 688, 12),
      ("Brave Browser", "com.brave.Browser", "159.1.101", 649, 41), ("Cloudflare WARP", "com.cloudflare.1dot1dot1dot1.macos", "2026.9", 527, 4),
      ("OBS", "com.obsproject.obs-studio", "32.1", 457, 260), ("VirtualBox", "org.virtualbox.app.VirtualBox", "7.2.22", 346, 400),
      ("IINA", "com.colliderli.iina", "1.4.2", 202, 8), ("The Unarchiver", "com.macpaw.site.theunarchiver", "4.3.9", 50, 33),
      ("Transmission", "org.m0k.transmission", "4.1.0", 24, 95),
    ].map { name, id, version, megabytes, days in
      (
        InstalledApp(
          url: URL(filePath: "/Applications/\(name).app"), name: name, bundleID: id, version: version,
          lastUsed: daysAgo(days)), Int64(megabytes) * 1_000_000
      )
    }
    static let appSizes = Dictionary(uniqueKeysWithValues: apps.map { ($0.app.id, $0.size) })

    static let leftovers: [CleanItem] = [
      item("Chrome", "The app's folder inside Google", "App data", 3_140, 0.1, isOn: true),
      item("Chrome", "The app's folder inside Google", "Caches", 2_130, 0.1, isOn: true),
      item("Temporary files", "Use the app's ID", "Caches", 104, nil, isOn: true),
      item(
        "com.google.keystone.agent.plist", "From the same maker", "Background items", 0.004, 60,
        warning: "Another installed app may use this too"),
      item("com.google.Chrome.plist", "Uses the app's ID", "Settings", 0.004, 1, isOn: true),
    ]

    static let diskEntries: [DiskEntry] = [
      ("Library", 106_880), ("Documents", 27_390), ("Projects", 20_660), ("Movies", 12_400), ("Downloads", 7_310),
      (".cargo", 4_880), (".npm", 3_770), ("go", 3_690), ("Pictures", 2_900), (".local", 2_310), (".cache", 2_110),
      (".rustup", 2_020), ("Desktop", 1_040), (".vscode", 893), (".pub-cache", 731),
    ].map { DiskEntry(url: URL(filePath: home + $0.0), size: Int64($0.1) * 1_000_000, isFolder: true) }

    static let cleanups: [Page: CleanupModel] = [
      .leftovers: model(.leftovers, [
        item("UTM", "com.utmapp.UTM", "Deleted apps", 514.6, 31), item("Bear", "net.shinyfrog.bear", "Deleted apps", 64.4, 270),
        item("TickTick", "com.TickTick.task.mac", "Deleted apps", 33.2, 140),
        item("Wpsoffice", "com.kingsoft.wpsoffice.mac.global", "Deleted apps", 15.8, 62),
        item("Nordvpn", "com.nordvpn.macos.helper", "Deleted apps", 2.9, 61),
        item("OrbStack", "dev.orbstack.OrbStack.privhelper", "Deleted apps", 1.4, 64),
        item("Raycast", "com.raycast.macos.shared", "Deleted apps", 0.45, 180),
        item("Rectangle", "com.knollsoft.Rectangle", "Deleted apps", 0.004, 410),
        item(
          "Cli", "com.vercel.cli", "Not certain", 0.02, 3, warning: "May belong to a command-line tool you still use"),
      ]),
      .developer: model(.developer, [
        item("storefront", "Rust build, ~/Projects/storefront/target", "Projects", 7_910, 48, isOn: true),
        item("docs-site", "Node packages, ~/Projects/docs-site/node_modules", "Projects", 728, 92, isOn: true),
        item(
          "dashboard", "Node packages, ~/Projects/dashboard/node_modules", "Projects", 398, 0.2,
          warning: "Project has uncommitted changes (they stay)"),
        item("notes-app", "Swift build, ~/Projects/notes-app/.build", "Projects", 322, 6),
        item("Go build cache", "Compiled packages and test results", "Tool caches", 3_440, nil, isOn: true),
        item("npm", "Downloaded packages and npx tools", "Tool caches", 1_770, nil, isOn: true),
        item("Cargo", "Downloaded crates and Git sources", "Tool caches", 1_470, nil, isOn: true),
        item("Homebrew", "Downloaded packages", "Tool caches", 1_140, nil, isOn: true),
        item(
          "Docker unused images", "Images no container uses", "Docker", 1_190, nil,
          warning: "Images you built yourself must be built again"),
      ]),
      .general: model(.general, []),
      .startup: model(.startup, [
        item(
          "Homebrew mysql", "/opt/homebrew/opt/mysql/bin/mysqld_safe", StartupScanner.brokenGroup, 0.004, nil,
          warning: "The program it starts no longer exists", isOn: true),
        item("Homebrew postgresql@17", "/opt/homebrew/opt/postgresql@17/bin/postgres", "When you sign in", 0.012, nil),
        item("Homebrew redis", "/opt/homebrew/opt/redis/bin/redis-server", "When you sign in", 0.012, nil),
        item("VirtualBox", "/Applications/VirtualBox.app/Contents/MacOS/vboxwebsrv", "When you sign in", 0.012, nil),
        item(
          "Cloudflare WARP", "/Applications/Cloudflare WARP.app/Contents/Resources/CloudflareWARP",
          "When the Mac starts", 0.004, nil),
        item("com.docker.socket", "/Library/PrivilegedHelperTools/com.docker.socket", "When the Mac starts", 0.004, nil),
      ]),
    ]

    private static func model(_ page: Page, _ items: [CleanItem]) -> CleanupModel { CleanupModel(page) { items } }

    private static func item(
      _ title: String, _ detail: String, _ group: String, _ megabytes: Double, _ days: Double?, warning: String? = nil,
      isOn: Bool = false
    ) -> CleanItem {
      CleanItem(
        title: title, detail: detail, group: group, paths: [URL(filePath: home + group + title)],
        size: Int64(megabytes * 1_000_000), method: .trash, lastUsed: days.map(daysAgo), warning: warning,
        isPreselected: isOn)
    }
  }
#endif
