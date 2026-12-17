import Foundation

/// A background item definition in a LaunchAgents or LaunchDaemons folder.
struct LaunchFile: Sendable {
  let url: URL
  let program: String?
  let group: String

  /// Its program is gone, so macOS tries and fails to start it. Unplugged drives don't count.
  var isBroken: Bool {
    guard let program, program.hasPrefix("/"), !program.hasPrefix("/Volumes/") else { return false }
    return !FileManager.default.fileExists(atPath: program)
  }

  static func all(in environment: Environment) -> [LaunchFile] {
    let folders = [
      (environment.library.appending(path: "LaunchAgents"), "When you sign in"),
      (environment.systemLibrary.appending(path: "LaunchAgents"), "When anyone signs in"),
      (environment.systemLibrary.appending(path: "LaunchDaemons"), "When the Mac starts"),
    ]
    return folders.flatMap { folder, group in
      folder.childNames.filter { $0.hasSuffix(".plist") }.sorted().map { name in
        let url = folder.appending(path: name)
        let values = NSDictionary(contentsOf: url)
        let program = values?["Program"] as? String ?? (values?["ProgramArguments"] as? [String])?.first
        return LaunchFile(url: url, program: program, group: group)
      }
    }
  }
}

public enum StartupScanner {
  public static let brokenGroup = "Broken"

  public static func scan(installed: [InstalledApp], environment: Environment = .current) -> [CleanItem] {
    LaunchFile.all(in: environment).map { file in
      let name = file.url.deletingPathExtension().lastPathComponent
      let owner = installed.first { app in
        file.program.map { URL(filePath: $0).isInside(app.url) } == true
          || app.identifiers.contains { name == $0 || name.hasPrefix($0 + ".") }
      }
      return CleanItem(
        title: owner?.name ?? name.replacing(/^homebrew\.mxcl\./, with: "Homebrew "),
        detail: file.program?.abbreviatingHome(environment.home) ?? name,
        group: file.isBroken ? brokenGroup : file.group, paths: [file.url], method: .trash,
        warning: file.isBroken ? "The program it starts no longer exists" : nil, isPreselected: file.isBroken)
    }.measured()
  }
}
