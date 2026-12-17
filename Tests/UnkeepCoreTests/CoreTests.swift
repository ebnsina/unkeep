import Foundation
import Testing

@testable import UnkeepCore

/// A throwaway Mac: a home folder and system folders inside the temporary directory.
final class FakeMac {
  let environment: Environment
  let base: URL

  init() throws {
    let path = realpath(FileManager.default.temporaryDirectory.path, nil)!
    defer { free(path) }
    base = URL(filePath: String(cString: path)).appending(path: "unkeep-\(UUID().uuidString)")
    environment = Environment(home: base.appending(path: "Users/me"), root: base)
    for folder in ["Users/me/.Trash", "Users/me/Library", "Applications", "Library"] {
      try FileManager.default.createDirectory(at: base.appending(path: folder), withIntermediateDirectories: true)
    }
  }
  deinit { try? FileManager.default.removeItem(at: base) }

  @discardableResult
  func file(_ path: String, bytes: Int = 10) throws -> URL {
    let url = base.appending(path: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 1, count: bytes).write(to: url)
    return url
  }

  func plist(_ path: String, _ values: [String: Any]) throws {
    let url = try file(path)
    try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0).write(to: url)
  }

  func app(_ name: String, _ id: String, team: String? = nil, names: Set<String> = []) -> InstalledApp {
    InstalledApp(
      url: base.appending(path: "Applications/\(name).app"), name: name, bundleID: id, teamID: team, names: names)
  }
  func exists(_ path: String) -> Bool { base.appending(path: path).existsOnDisk }
}

private let library = "Users/me/Library"

@Suite struct LeftoverTests {
  @Test func findsFilesByIdentifierNameMakerFolderAndLaunchTarget() throws {
    let mac = try FakeMac()
    let app = mac.app("Google Chrome", "com.google.Chrome", team: "EQHXZ8M8AV")
    for path in [
      "Preferences/com.google.Chrome.plist", "Caches/com.google.Chrome/x", "Containers/com.google.Chrome.helper/x",
      "Group Containers/EQHXZ8M8AV.shared/x", "Application Support/Google/Chrome/x", "Logs/Google Chrome/x",
    ] { try mac.file("\(library)/\(path)") }
    try mac.plist(
      "\(library)/LaunchAgents/odd-name.plist", ["Program": app.url.appending(path: "Contents/MacOS/x").path])

    let found = LeftoverFinder(installed: [app], environment: mac.environment).leftovers(of: app)
    #expect(
      Set(found.map(\.title)) == [
        "com.google.Chrome.plist", "com.google.Chrome", "com.google.Chrome.helper", "EQHXZ8M8AV.shared", "Chrome",
        "Google Chrome", "odd-name.plist",
      ])
    #expect(found.allSatisfy { $0.isPreselected })
  }

  @Test func leavesFilesOfOtherApps() throws {
    let mac = try FakeMac()
    let chrome = mac.app("Google Chrome", "com.google.Chrome", team: "EQHXZ8M8AV")
    let canary = mac.app("Google Chrome Canary", "com.google.Chrome.canary", team: "EQHXZ8M8AV")
    for path in [
      "Preferences/com.google.Chrome.canary.plist", "Preferences/com.google.ChromeRemote.plist",
      "Application Support/Google/Chrome Canary/x", "Application Support/Other/x",
      "Group Containers/EQHXZ8M8AV.shared/x",
    ] { try mac.file("\(library)/\(path)") }

    let found = LeftoverFinder(installed: [chrome, canary], environment: mac.environment).leftovers(of: chrome)
    #expect(found.map(\.title) == ["EQHXZ8M8AV.shared"])
    #expect(found.first?.isPreselected == false)
  }

  @Test func browserForTestingIsNotPartOfChrome() throws {
    let mac = try FakeMac()
    try mac.file("\(library)/Preferences/com.google.chrome.for.testing.plist")
    try mac.file("\(library)/Preferences/com.google.chrome.plist")
    let app = mac.app("Google Chrome", "com.google.Chrome")
    let found = LeftoverFinder(installed: [app], environment: mac.environment).leftovers(of: app)
    #expect(found.map(\.title) == ["com.google.chrome.plist"])
  }

  @Test func dockerKeepsVolumesUnselectedAndFindsItsHelper() throws {
    let mac = try FakeMac()
    try mac.file("\(library)/Containers/com.docker.docker/Data/Docker.raw")
    try mac.file("Library/PrivilegedHelperTools/com.docker.socket")
    try mac.plist(
      "Library/LaunchDaemons/com.docker.socket.plist",
      ["Program": "/Library/PrivilegedHelperTools/com.docker.socket"])
    let app = mac.app("Docker", "com.docker.docker")
    let found = LeftoverFinder(installed: [app], environment: mac.environment).leftovers(of: app)
    #expect(Set(found.filter(\.isPreselected).map(\.title)) == ["com.docker.socket", "com.docker.socket.plist"])
    #expect(found.first { $0.title == "com.docker.docker" }?.warning != nil)
    let orphans = OrphanFinder(installed: [app], environment: mac.environment, isKnownElsewhere: { _ in false })
    #expect(orphans.scan().isEmpty)
  }

  @Test func possibleCommandLineToolsAreMarkedUncertain() throws {
    let mac = try FakeMac()
    try mac.file("\(library)/Application Support/com.vercel.cli/auth.json")
    let found = OrphanFinder(installed: [], environment: mac.environment, isKnownElsewhere: { _ in false }).scan()
    #expect(found.map(\.group) == ["Not certain"])
    #expect(found.first?.warning != nil)
  }

  @Test func homeFolderNameMatchesAreNotSelected() throws {
    let mac = try FakeMac()
    try mac.file("Users/me/.config/zed/settings.json")
    let app = mac.app("Zed", "dev.zed.Zed")
    let found = LeftoverFinder(installed: [app], environment: mac.environment).leftovers(of: app)
    #expect(found.count == 1 && found[0].isPreselected == false && found[0].warning != nil)
  }

  @Test func orphansSkipInstalledAppsLibrariesAndApple() throws {
    let mac = try FakeMac()
    for name in [
      "net.shinyfrog.bear.plist", "com.docker.docker.plist", "com.apple.finder.plist", "com.segment.storage.x.plist",
      "notes.plist", "com.known.elsewhere.plist",
    ] { try mac.file("\(library)/Preferences/\(name)") }
    try mac.file("\(library)/Group Containers/9K33E3U3T4.net.shinyfrog.bear/x")
    let finder = OrphanFinder(
      installed: [mac.app("Docker", "com.docker.docker")], environment: mac.environment,
      isKnownElsewhere: { $0 == "com.known.elsewhere" })
    let found = finder.scan()
    #expect(found.map(\.title) == ["Bear"])
    #expect(found.first?.paths.count == 2)
    #expect(found.first?.isPreselected == false)
  }

  @Test func findsBrokenBackgroundItems() throws {
    let mac = try FakeMac()
    try mac.plist("Library/LaunchDaemons/com.gone.app.plist", ["ProgramArguments": ["/nope/gone", "run"]])
    try mac.plist("\(library)/LaunchAgents/com.ok.app.plist", ["Program": "/bin/ls"])
    let found = StartupScanner.scan(installed: [], environment: mac.environment)
    #expect(found.filter(\.isPreselected).map(\.title) == ["com.gone.app"])
    #expect(found.count == 2)
  }
}

@Suite struct SearchTests {
  @Test func matchesNamesAndIdentifiers() throws {
    let app = try FakeMac().app("Visual Studio Code", "com.microsoft.VSCode", names: ["Code"])
    for search in ["", "  ", "visual", "CODE", " studio ", "microsoft"] { #expect(app.matches(search), "\(search)") }
    #expect(!app.matches("slack"))
  }
}

@Suite struct SafetyTests {
  @Test func refusesImportantPlaces() throws {
    let mac = try FakeMac()
    let safety = SafetyGuard(mac.environment)
    for path in [
      "Users/me", "Users/me/Library", "Users/me/Library/Caches", "Users/me/Documents", "Users/me/.ssh", "Applications",
      "Library/LaunchDaemons", "System/x", "Users/other/file", "\(library)/Keychains/login.keychain-db",
      "\(library)/Preferences/com.apple.finder.plist", "\(library)/Mail/V10", "Users/me/Library/../Library",
    ] {
      try FileManager.default.createDirectory(
        at: mac.base.appending(path: path).deletingLastPathComponent(), withIntermediateDirectories: true)
      #expect(!safety.allows(mac.base.appending(path: path)), "\(path)")
    }
    #expect(!SafetyGuard().allows(URL(filePath: "/")))
    #expect(!SafetyGuard().allows(URL(filePath: "/usr/bin/ls")))
    #expect(!SafetyGuard().allows(URL(filePath: NSHomeDirectory())))
  }

  @Test func refusesLinkedFolderLeadingOutside() throws {
    let mac = try FakeMac()
    try mac.file("System/secret/data")
    let link = mac.environment.home.appending(path: "link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: mac.base.appending(path: "System/secret"))
    #expect(!SafetyGuard(mac.environment).allows(link.appending(path: "data")))
    #expect(SafetyGuard(mac.environment).allows(link))
  }

  @Test func removerRefusesProtectedPathEvenWhenAsked() throws {
    let mac = try FakeMac()
    try mac.file("Users/me/Documents/thesis.txt")
    let item = CleanItem(
      title: "x", detail: "", group: "", paths: [mac.environment.home.appending(path: "Documents")], method: .delete)
    let report = Remover(mac.environment).remove([item])
    #expect(report.removed.isEmpty && report.failures.count == 1)
    #expect(mac.exists("Users/me/Documents/thesis.txt"))
  }
}

@Suite struct RemoverTests {
  @Test func deletesReadOnlyGoModules() throws {
    let mac = try FakeMac()
    let file = try mac.file("Users/me/go/pkg/mod/example.com/a@v1/a.go")
    chmod(file.path, 0o444)
    chmod(file.deletingLastPathComponent().path, 0o555)
    let item = CleanItem(
      title: "Go", detail: "", group: "", paths: [mac.environment.home.appending(path: "go/pkg/mod")], method: .delete)
    let report = Remover(mac.environment).remove([item])
    #expect(report.failures.isEmpty)
    #expect(!mac.exists("Users/me/go/pkg/mod"))
  }

  @Test func uninstallMovesAppAndLeftoversToTrashWithoutOverwriting() throws {
    let mac = try FakeMac()
    try mac.file("Applications/Demo.app/Contents/MacOS/Demo")
    try mac.file("\(library)/Caches/com.demo.app/x")
    try mac.file("Users/me/.Trash/Demo.app/older")
    let app = mac.app("Demo", "com.demo.app")
    let leftovers = LeftoverFinder(installed: [app], environment: mac.environment).leftovers(of: app)
    let report = Remover(mac.environment).uninstall(app, size: 10, leftovers: leftovers)
    #expect(report.failures.isEmpty && report.removed.count == 2)
    #expect(!mac.exists("Applications/Demo.app") && !mac.exists("\(library)/Caches/com.demo.app"))
    #expect(mac.exists("Users/me/.Trash/Demo.app/older") && mac.exists("Users/me/.Trash/com.demo.app/x"))
    #expect(mac.environment.trash.childNames.filter { $0.hasPrefix("Demo") }.count == 2)
  }

  @Test func deletingLinkKeepsItsTarget() throws {
    let mac = try FakeMac()
    try mac.file("Users/me/real/data")
    let link = mac.environment.home.appending(path: "link")
    try FileManager.default.createSymbolicLink(
      at: link, withDestinationURL: mac.environment.home.appending(path: "real"))
    let report = Remover(mac.environment).remove([
      CleanItem(title: "l", detail: "", group: "", paths: [link], method: .delete)
    ])
    #expect(report.failures.isEmpty && !link.existsOnDisk && mac.exists("Users/me/real/data"))
  }
}

@Suite struct DeveloperTests {
  @Test func findsOnlyProvenBuildFolders() throws {
    let mac = try FakeMac()
    for path in [
      "web/package.json", "web/node_modules/a/package.json", "web/node_modules/a/node_modules/b/x", "api/Cargo.toml",
      "api/target/debug/x", "notes/target/plan.txt", "shop/packages/ui/package.json",
      "shop/packages/ui/node_modules/x",
    ] { try mac.file("Users/me/Sites/\(path)") }
    let items = DeveloperScanner(mac.environment).projectItems(in: [mac.environment.home.appending(path: "Sites")])
    #expect(Set(items.map(\.title)) == ["web", "api", "ui"])
    #expect(items.count == 3)
    #expect(items.allSatisfy { !$0.isPreselected })
  }

  @Test func selectsIdleProjectsButNotFoldersSavedInGit() throws {
    let mac = try FakeMac()
    let old = Date.now.addingTimeInterval(-90 * 86_400)
    for name in ["idle", "tracked"] {
      let marker = try mac.file("Users/me/Sites/\(name)/package.json")
      try mac.file("Users/me/Sites/\(name)/node_modules/x")
      if name == "tracked" {
        let project = marker.deletingLastPathComponent().path
        #expect(Shell.run(["git", "-C", project, "init", "-q"]).succeeded)
        #expect(Shell.run(["git", "-C", project, "add", "-f", "."]).succeeded)
      }
      try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: marker.path)
    }
    let items = DeveloperScanner(mac.environment).projectItems(in: [mac.environment.home.appending(path: "Sites")])
    #expect(items.first { $0.title == "idle" }?.isPreselected == true)
    #expect(items.first { $0.title == "tracked" }?.isPreselected == false)
    #expect(items.first { $0.title == "tracked" }?.method == .trash)
  }

  @Test func readsDockerSizes() {
    #expect(DeveloperScanner.dockerBytes("1.188GB (5%)") == 1_188_000_000)
    #expect(DeveloperScanner.dockerBytes("0B") == 0)
    #expect(DeveloperScanner.dockerBytes("") == nil)
  }
}

@Suite struct DiskScannerTests {
  @Test func agreesWithDuAndCountsHardLinksOnce() throws {
    let mac = try FakeMac()
    for index in 0..<300 { try mac.file("Users/me/data/\(index % 7)/\(index)", bytes: index * 100) }
    let original = try mac.file("Users/me/data/big", bytes: 1_000_000)
    try FileManager.default.linkItem(at: original, to: mac.base.appending(path: "Users/me/data/linked"))
    let folder = mac.environment.home.appending(path: "data")
    let expected = Int64(Shell.run(["du", "-sk", folder.path]).output.split(separator: "\t")[0])! * 1024
    #expect(DiskScanner.size(of: folder) == expected)
    #expect(DiskScanner.size(of: mac.base.appending(path: "missing")) == 0)
  }
}

@Suite struct TreemapTests {
  @Test func areasMatchSizes() {
    let sizes: [Int64] = [50, 25, 15, 10]
    let rects = Treemap.layout(sizes, in: CGRect(x: 0, y: 0, width: 200, height: 100))
    for (size, rect) in zip(sizes, rects) { #expect(abs(rect.width * rect.height - CGFloat(size) * 200) < 0.01) }
    #expect(Treemap.layout([], in: .zero).isEmpty && Treemap.layout([0, 0], in: .zero).count == 2)
  }
}
