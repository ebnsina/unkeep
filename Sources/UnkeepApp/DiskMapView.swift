import SwiftUI
import UnkeepCore

struct DiskMapView: View {
  private static let home = FileManager.default.homeDirectoryForCurrentUser
  private static let tileLimit = 40

  @SwiftUI.Environment(Store.self) private var store
  @State private var folder = home
  /// Folders already measured, so going back is instant.
  @State private var measured: [URL: [DiskEntry]] = [:]
  @State private var failed = false
  @State private var pending: DiskEntry?
  @State private var report: RemovalReport?

  var body: some View {
    VStack(spacing: 0) {
      PageHeader(title: "Disk map", subtitle: "What takes up space, folder by folder") {
        Button("Choose folder…", action: choose).buttonStyle(QuietButton())
        Button("Scan again") { measured[folder] = nil }.buttonStyle(QuietButton()).disabled(measured[folder] == nil)
          .keyboardShortcut("r")
      }
      path.padding(.horizontal, 28).padding(.bottom, 12)
      if failed {
        MessageView(
          symbol: "lock", title: "Can't open this folder", message: "Unkeep doesn't have permission to read it.")
      } else if let entries = measured[folder] {
        if entries.isEmpty {
          MessageView(symbol: "folder", title: "Empty folder", message: "There's nothing in here.")
        } else {
          map(entries.filter { $0.size > 0 }.prefix(Self.tileLimit).map { $0 }, total: entries.count)
        }
      } else {
        BusyView(message: "Measuring \(name(of: folder))…")
      }
    }
    .task(id: measured[folder] == nil ? folder : nil) { await measure() }
    .confirmationDialog(
      "Move \(pending?.name ?? "") to the Trash?",
      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending
    ) { entry in
      Button("Move to Trash", role: .destructive) { Task { await remove(entry) } }
    } message: { entry in
      Text("It uses \(entry.size.asSize). You can restore it from the Trash.")
    }
    .sheet(isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
      if let report { ReportView(report: report) }
    }
  }

  private var path: some View {
    HStack(spacing: 6) {
      ForEach(Array(ancestors.enumerated()), id: \.element) { index, url in
        if index > 0 { Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(Theme.muted) }
        Button(name(of: url)) { open(url) }
          .buttonStyle(.plain).font(url == folder ? .strong : .body)
          .foregroundStyle(url == folder ? Theme.ink : Theme.muted)
      }
      Spacer()
      if let entries = measured[folder] {
        Text(entries.reduce(0) { $0 + $1.size }.asSize).font(.number).foregroundStyle(Theme.muted)
      }
    }
    .lineLimit(1)
  }

  private func name(of url: URL) -> String {
    url == Self.home ? "Home" : url.path == "/" ? "Mac" : url.lastPathComponent
  }

  private var ancestors: [URL] {
    var result = [folder]
    while let first = result.first, first != Self.home, first.path != "/" {
      result.insert(first.deletingLastPathComponent(), at: 0)
    }
    return result
  }

  private func map(_ entries: [DiskEntry], total: Int) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      GeometryReader { proxy in
        let rects = Treemap.layout(entries.map(\.size), in: CGRect(origin: .zero, size: proxy.size))
        ForEach(Array(zip(entries, rects)), id: \.0.id) { entry, rect in
          Tile(entry: entry, size: rect.size) { entry.isFolder ? open(entry.url) : reveal(entry) }
            .frame(width: max(0, rect.width - 2), height: max(0, rect.height - 2))
            .position(x: rect.midX, y: rect.midY)
            .contextMenu {
              Button("Show in Finder") { reveal(entry) }
              Button("Move to Trash…") { pending = entry }
            }
        }
      }
      if total > entries.count {
        Text("Showing the \(entries.count) largest of \(total.formatted()) items").font(.small)
          .foregroundStyle(Theme.muted)
      }
    }
    .padding(.horizontal, 28).padding(.bottom, 24)
  }

  private func open(_ url: URL) {
    failed = false
    folder = url
  }

  private func reveal(_ entry: DiskEntry) { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }

  private func measure() async {
    #if DEBUG
      if Sample.isOn {
        measured[folder] = Sample.diskEntries
        return
      }
    #endif
    let target = folder
    guard measured[target] == nil else { return }
    let entries = await Task.detached(priority: .userInitiated) { try? DiskEntry.contents(of: target) }.value
    guard !Task.isCancelled, folder == target else { return }
    failed = entries == nil
    if let entries { measured[target] = entries }
  }

  private func remove(_ entry: DiskEntry) async {
    let item = CleanItem(
      title: entry.name, detail: entry.url.path, group: "Disk map", paths: [entry.url], size: entry.size,
      method: .trash)
    report = await Task.detached(priority: .userInitiated) { Remover().remove([item]) }.value
    // Every parent's total changed too.
    if report?.removed.isEmpty == false { measured = [:] }
    store.refreshDisk()
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    if panel.runModal() == .OK, let url = panel.url { open(url) }
  }
}

private struct Tile: View {
  let entry: DiskEntry
  let size: CGSize
  let action: () -> Void
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      ZStack(alignment: .topLeading) {
        entry.isFolder ? Theme.accent.opacity(isHovering ? 0.3 : 0.16) : Theme.ink.opacity(isHovering ? 0.16 : 0.08)
        if size.width > 64, size.height > 40 {
          VStack(alignment: .leading, spacing: 2) {
            Text(entry.name).font(.strong).lineLimit(1).truncationMode(.middle)
            Text(entry.size.asSize).font(.number).foregroundStyle(Theme.muted).lineLimit(1)
          }
          .padding(8)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain).onHover { isHovering = $0 }
    .help("\(entry.name), \(entry.size.asSize)")
    .accessibilityLabel("\(entry.name), \(entry.size.asSize)")
    .accessibilityHint(entry.isFolder ? "Opens the folder" : "Shows the file in Finder")
  }
}
