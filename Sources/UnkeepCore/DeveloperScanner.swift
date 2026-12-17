import Foundation

/// Finds build folders in projects, package manager caches and tool data.
public struct DeveloperScanner: Sendable {
  let environment: Environment
  /// Projects untouched for this long are selected.
  static let idleDays = 30

  public init(_ environment: Environment = .current) { self.environment = environment }

  public func scan() -> [CleanItem] {
    let files = projectItems(in: environment.projectFolders) + cacheItems() + toolchainItems()
    return (files.measured().filter { $0.size > 0 } + dockerItems() + simulatorItems()).largestFirst()
  }

  // MARK: - Projects

  struct Artifact: Sendable {
    let folder: String
    /// A file beside the folder that proves what made it.
    let markers: [String]
    let kind: String
  }

  static let artifacts = [
    Artifact(folder: "node_modules", markers: ["package.json"], kind: "Node packages"),
    Artifact(folder: ".next", markers: ["package.json"], kind: "Next.js build"),
    Artifact(folder: ".nuxt", markers: ["package.json"], kind: "Nuxt build"),
    Artifact(folder: ".svelte-kit", markers: ["package.json"], kind: "SvelteKit build"),
    Artifact(folder: ".turbo", markers: ["package.json"], kind: "Turborepo cache"),
    Artifact(folder: ".parcel-cache", markers: ["package.json"], kind: "Parcel cache"),
    Artifact(folder: ".angular", markers: ["package.json"], kind: "Angular cache"),
    Artifact(folder: "target", markers: ["Cargo.toml"], kind: "Rust build"),
    Artifact(folder: "target", markers: ["pom.xml"], kind: "Maven build"),
    Artifact(folder: ".gradle", markers: ["build.gradle", "build.gradle.kts"], kind: "Gradle cache"),
    Artifact(folder: "build", markers: ["build.gradle", "build.gradle.kts"], kind: "Gradle build"),
    Artifact(folder: ".build", markers: ["Package.swift"], kind: "Swift build"),
    Artifact(folder: "Pods", markers: ["Podfile"], kind: "CocoaPods"),
    Artifact(folder: ".dart_tool", markers: ["pubspec.yaml"], kind: "Dart cache"),
    Artifact(folder: "build", markers: ["pubspec.yaml"], kind: "Flutter build"),
    Artifact(folder: "vendor", markers: ["composer.json"], kind: "PHP packages"),
    Artifact(folder: ".venv", markers: ["pyproject.toml", "requirements.txt"], kind: "Python packages"),
    Artifact(folder: "venv", markers: ["pyproject.toml", "requirements.txt"], kind: "Python packages"),
    Artifact(folder: ".zig-cache", markers: ["build.zig"], kind: "Zig cache"),
    Artifact(folder: "_build", markers: ["mix.exs"], kind: "Elixir build"),
    Artifact(folder: ".terraform", markers: [".terraform.lock.hcl"], kind: "Terraform plug-ins"),
  ]
  private static let artifactFolders = Set(artifacts.map(\.folder))

  func projectItems(in folders: [URL]) -> [CleanItem] {
    var found: [(url: URL, kind: String, project: URL)] = []
    func walk(_ folder: URL, depth: Int) {
      guard
        let children = try? FileManager.default.contentsOfDirectory(
          at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
      else { return }
      let names = Set(children.map(\.lastPathComponent))
      for child in children {
        let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values?.isDirectory == true, values?.isSymbolicLink != true else { continue }
        let name = child.lastPathComponent
        if let artifact = Self.artifacts.first(where: { $0.folder == name && !names.isDisjoint(with: $0.markers) }) {
          found.append((child, artifact.kind, folder))
        } else if depth < 8, !name.hasPrefix("."), name != "node_modules" {
          walk(child, depth: depth + 1)
        }
      }
    }
    for folder in folders { walk(folder, depth: 0) }

    let idleSince = Date.now.addingTimeInterval(-Double(Self.idleDays) * 86_400)
    return concurrentMap(found) { url, kind, project in
      let git = ["git", "-C", project.path, "--no-optional-locks", "-c", "core.fsmonitor=false"]
      let isTracked = !Shell.run(git + ["ls-files", "--", url.lastPathComponent]).output.isEmpty
      let hasChanges = !Shell.run(git + ["status", "--porcelain", "--", "."]).output.isEmpty
      let lastUsed = Self.lastWorkedOn(project)
      let warning =
        isTracked ? "Saved in Git, so deleting it changes the project"
        : hasChanges ? "Project has uncommitted changes (they stay)" : nil
      return CleanItem(
        title: project.lastPathComponent, detail: "\(kind), \(url.path.abbreviatingHome(environment.home))",
        group: "Projects", paths: [url], method: isTracked ? .trash : .delete, lastUsed: lastUsed, warning: warning,
        isPreselected: !isTracked && (lastUsed ?? .now) < idleSince)
    }
  }

  /// Newest change among the project's own files and its Git activity, ignoring build folders.
  private static func lastWorkedOn(_ project: URL) -> Date? {
    var candidates = project.childNames
      .filter { !artifactFolders.contains($0) && $0 != ".git" && $0 != ".DS_Store" }
      .map { project.appending(path: $0) }
    candidates += ["index", "HEAD", "logs/HEAD"].map { project.appending(path: ".git/\($0)") }
    return candidates.compactMap(\.modified).max()
  }

  // MARK: - Caches

  struct Cache: Sendable {
    let title: String
    let detail: String
    let paths: [String]
    var warning: String? = nil
    var method = CleanItem.Method.delete
  }

  // shortcut: default locations only; read `npm config`, `go env` and CARGO_HOME if someone moves them.
  static let caches = [
    Cache(title: "npm", detail: "Downloaded packages and npx tools", paths: [".npm/_cacache", ".npm/_npx", ".npm/_logs"]),
    Cache(
      title: "pnpm store", detail: "Shared packages; reinstalling downloads them again",
      paths: ["Library/pnpm/store", ".pnpm-store", ".local/share/pnpm/store", "Library/Caches/pnpm"]),
    Cache(title: "Yarn", detail: "Downloaded packages", paths: ["Library/Caches/Yarn", ".yarn/berry/cache"]),
    Cache(title: "Bun", detail: "Downloaded packages", paths: [".bun/install/cache"]),
    Cache(title: "Deno", detail: "Downloaded modules", paths: ["Library/Caches/deno"]),
    Cache(title: "Corepack", detail: "Downloaded package managers", paths: [".cache/node/corepack"]),
    Cache(
      title: "node-gyp and Electron", detail: "Build headers and downloads",
      paths: ["Library/Caches/node-gyp", "Library/Caches/electron", "Library/Caches/electron-builder"]),
    Cache(
      title: "Test browsers", detail: "Playwright, Puppeteer and Cypress",
      paths: ["Library/Caches/ms-playwright", ".cache/puppeteer", "Library/Caches/Cypress"]),
    Cache(
      title: "Cargo", detail: "Downloaded crates and Git sources",
      paths: [".cargo/registry/cache", ".cargo/registry/src", ".cargo/registry/index", ".cargo/git/db", ".cargo/git/checkouts"]),
    Cache(title: "Cargo builds", detail: "Shared build folder", paths: [".cargo/build"]),
    Cache(title: "sccache", detail: "Compiled Rust and C++ objects", paths: ["Library/Caches/Mozilla.sccache"]),
    Cache(title: "Rust downloads", detail: "rustup's temporary files", paths: [".rustup/downloads", ".rustup/tmp"]),
    Cache(title: "Go build cache", detail: "Compiled packages and test results", paths: ["Library/Caches/go-build"]),
    Cache(title: "Go modules", detail: "Downloaded modules and toolchains", paths: ["go/pkg/mod"]),
    Cache(
      title: "Go tools", detail: "gopls, golangci-lint and goimports",
      paths: ["Library/Caches/gopls", "Library/Caches/golangci-lint", "Library/Caches/goimports"]),
    Cache(title: "Homebrew", detail: "Downloaded packages", paths: ["Library/Caches/Homebrew"]),
    Cache(
      title: "Python", detail: "pip, uv and Poetry downloads",
      paths: ["Library/Caches/pip", ".cache/uv", "Library/Caches/pypoetry"]),
    Cache(title: "Composer", detail: "Downloaded PHP packages", paths: ["Library/Caches/composer", ".composer/cache"]),
    Cache(title: "Gradle", detail: "Downloaded libraries and versions", paths: [".gradle/caches", ".gradle/wrapper/dists"]),
    Cache(title: "CocoaPods", detail: "Downloaded pods", paths: ["Library/Caches/CocoaPods"]),
    Cache(title: "Dart and Flutter", detail: "Downloaded packages", paths: [".pub-cache/hosted", ".pub-cache/git"]),
    Cache(title: "Swift packages", detail: "Downloaded packages", paths: ["Library/Caches/org.swift.swiftpm"]),
    Cache(title: "JetBrains", detail: "Indexes; the next start is slower", paths: ["Library/Caches/JetBrains"]),
    Cache(title: "Xcode DerivedData", detail: "Builds and indexes", paths: ["Library/Developer/Xcode/DerivedData"]),
    Cache(
      title: "Simulator caches", detail: "Rebuilt when a simulator starts",
      paths: ["Library/Developer/CoreSimulator/Caches"]),
    Cache(
      title: "Device support", detail: "Debug files for iPhones you connected",
      paths: ["Library/Developer/Xcode/iOS DeviceSupport", "Library/Developer/Xcode/watchOS DeviceSupport"]),
    Cache(
      title: "Xcode archives", detail: "Builds you archived", paths: ["Library/Developer/Xcode/Archives"],
      warning: "Needed to read crash reports from released apps", method: .trash),
    Cache(
      title: "Maven", detail: "Downloaded libraries", paths: [".m2/repository"],
      warning: "May hold libraries you installed by hand", method: .trash),
    Cache(
      title: "AI models", detail: "Ollama and Hugging Face", paths: [".ollama/models", ".cache/huggingface"],
      warning: "Large to download again"),
  ]

  private func cacheItems() -> [CleanItem] {
    Self.caches.compactMap { cache in
      let paths = cache.paths.map { environment.home.appending(path: $0) }.filter(\.existsOnDisk)
      guard !paths.isEmpty else { return nil }
      return CleanItem(
        title: cache.title, detail: cache.detail, group: "Tool caches", paths: paths, method: cache.method,
        warning: cache.warning, isPreselected: cache.warning == nil)
    }
  }

  private func toolchainItems() -> [CleanItem] {
    let settings = try? String(contentsOf: environment.home.appending(path: ".rustup/settings.toml"), encoding: .utf8)
    let sources = [
      (".rustup/toolchains", "Rust"), (".nvm/versions/node", "Node.js"), (".local/share/fnm/node-versions", "Node.js"),
      ("Library/Application Support/fnm/node-versions", "Node.js"), (".volta/tools/image/node", "Node.js"),
      (".local/share/mise/installs/node", "Node.js"), (".local/share/mise/installs/go", "Go"),
      (".pyenv/versions", "Python"),
    ]
    return sources.flatMap { path, tool in
      let folder = environment.home.appending(path: path)
      return folder.childNames.filter { !$0.hasPrefix(".") && settings?.contains("\"\($0)\"") != true }
        .map { folder.appending(path: $0) }.filter { $0.isExistingDirectory && !$0.isSymbolicLink }
        .map { url in
          CleanItem(
            title: "\(tool) \(url.lastPathComponent)", detail: url.path.abbreviatingHome(environment.home),
            group: "Installed versions", paths: [url], method: .trash, lastUsed: url.modified,
            warning: "Projects that need this version will stop building")
        }
    }
  }

  // MARK: - Tools that clean up after themselves

  /// Docker volumes hold databases and other real data, so they are never offered.
  private func dockerItems() -> [CleanItem] {
    let result = Shell.run(["docker", "system", "df", "--format", "{{json .}}"], timeout: 15)
    guard result.succeeded else { return [] }
    return result.output.split(separator: "\n").compactMap { line in
      guard let row = try? JSONDecoder().decode([String: String].self, from: Data(line.utf8)),
        let size = Self.dockerBytes(row["Reclaimable"] ?? ""), size > 0
      else { return nil }
      switch row["Type"] {
      case "Build Cache":
        return CleanItem(
          title: "Docker build cache", detail: "Unused layers from past builds", group: "Docker", size: size,
          method: .command(["docker", "builder", "prune", "--force"]), isPreselected: true)
      case "Images":
        return CleanItem(
          title: "Docker unused images", detail: "Images no container uses", group: "Docker", size: size,
          method: .command(["docker", "image", "prune", "--all", "--force"]),
          warning: "Images you built yourself must be built again")
      case "Containers":
        return CleanItem(
          title: "Docker stopped containers", detail: "Containers that aren't running", group: "Docker", size: size,
          method: .command(["docker", "container", "prune", "--force"]),
          warning: "Files saved only inside a container are lost")
      default: return nil
      }
    }
  }

  /// Reads "1.188GB (5%)".
  static func dockerBytes(_ text: String) -> Int64? {
    let text = text.prefix { $0 != " " }
    let number = text.prefix { $0.isNumber || $0 == "." }
    let units: [String: Double] = ["b": 1, "kb": 1e3, "mb": 1e6, "gb": 1e9, "tb": 1e12]
    guard let value = Double(number), let unit = units[text.dropFirst(number.count).lowercased()] else { return nil }
    return Int64(value * unit)
  }

  private func simulatorItems() -> [CleanItem] {
    let devices = environment.library.appending(path: "Developer/CoreSimulator/Devices")
    guard devices.isExistingDirectory else { return [] }
    let result = Shell.run(["xcrun", "simctl", "list", "devices", "--json"])
    guard result.succeeded,
      let list = try? JSONDecoder().decode(SimulatorList.self, from: Data(result.output.utf8))
    else { return [] }
    let simulators = list.devices.values.joined().filter { $0.state == "Shutdown" }
    let sizes = DiskScanner.sizes(of: simulators.map { devices.appending(path: $0.udid) })
    return zip(simulators, sizes).filter { $0.1 > 50_000_000 }.map { simulator, size in
      CleanItem(
        title: simulator.name,
        detail: simulator.isAvailable ? "Simulator and the apps on it" : "Simulator for a version no longer installed",
        group: "Simulators", size: size, method: .command(["xcrun", "simctl", "delete", simulator.udid]),
        warning: simulator.isAvailable ? "Deletes the apps and data on it" : nil, isPreselected: !simulator.isAvailable)
    }
  }

  private struct SimulatorList: Decodable {
    struct Device: Decodable {
      let udid: String
      let name: String
      let state: String
      let isAvailable: Bool
    }
    let devices: [String: [Device]]
  }
}

extension String {
  func abbreviatingHome(_ home: URL) -> String {
    hasPrefix(home.path + "/") ? "~" + dropFirst(home.path.count) : self
  }
}

extension URL {
  var isSymbolicLink: Bool { (try? resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true }
}
