import Foundation

enum Shell {
  struct Result: Sendable {
    let status: Int32
    let output: String
    let error: String
    var succeeded: Bool { status == 0 }
  }

  /// Apps opened from Finder don't get the user's shell PATH, so the usual tool folders are added here.
  private static let environment: [String: String] = {
    var values = ProcessInfo.processInfo.environment
    let home = NSHomeDirectory()
    values["PATH"] = [
      "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.docker/bin",
      "/Applications/Docker.app/Contents/Resources/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
    ].joined(separator: ":")
    return values
  }()

  static func run(_ arguments: [String], timeout: TimeInterval = 30) -> Result {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/env")
    process.arguments = arguments
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    let output = Pipe()
    let error = Pipe()
    process.standardOutput = output
    process.standardError = error
    do { try process.run() } catch {
      return Result(status: -1, output: "", error: error.localizedDescription)
    }
    let timer = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)

    // Both pipes are drained at once: a full one would block the process forever.
    let errorData = Locked(Data())
    let group = DispatchGroup()
    let errorHandle = error.fileHandleForReading
    DispatchQueue.global().async(group: group) {
      let data = errorHandle.readDataToEndOfFile()
      errorData.withLock { $0 = data }
    }
    let outputData = output.fileHandleForReading.readDataToEndOfFile()
    group.wait()
    process.waitUntilExit()
    timer.cancel()
    return Result(
      status: process.terminationStatus, output: String(decoding: outputData, as: UTF8.self),
      error: errorData.withLock { String(decoding: $0, as: UTF8.self) })
  }

  static func quote(_ text: String) -> String {
    "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }
}
