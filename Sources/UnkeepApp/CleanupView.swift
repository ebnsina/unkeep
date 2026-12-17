import SwiftUI
import UnkeepCore

struct CleanupView: View {
  @Bindable var model: CleanupModel
  @SwiftUI.Environment(Store.self) private var store
  @State private var isConfirming = false

  var body: some View {
    VStack(spacing: 0) {
      PageHeader(title: model.page.title, subtitle: subtitle) {
        if model.page == .developer { ProjectFoldersMenu { Task { await model.scan() } } }
        if model.page == .startup {
          Button("Login Items settings") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
          }.buttonStyle(QuietButton())
        }
        Button("Scan again") { Task { await model.scan() } }
          .buttonStyle(QuietButton()).disabled(model.phase != .ready).keyboardShortcut("r")
      }
      switch model.phase {
      case .idle, .scanning: BusyView(message: "Looking through your Mac…")
      case .cleaning: BusyView(message: "Removing \(model.selected.count) items…")
      case .ready where model.items.isEmpty:
        MessageView(symbol: "checkmark", title: "Nothing to clean", message: emptyMessage)
      case .ready: results
      }
    }
    .task { if model.phase == .idle { await model.scan() } }
    .confirmationDialog("Remove \(model.selected.count) items?", isPresented: $isConfirming) {
      Button("Remove", role: .destructive) {
        Task {
          await model.clean()
          store.refreshDisk()
        }
      }
    } message: {
      Text(confirmation)
    }
    .sheet(isPresented: Binding(get: { model.report != nil }, set: { if !$0 { model.report = nil } })) {
      if let report = model.report { ReportView(report: report) }
    }
  }

  private var results: some View {
    VStack(spacing: 0) {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 24) {
          ForEach(model.groups, id: \.name) { group in
            VStack(alignment: .leading, spacing: 6) {
              GroupHeader(
                name: group.name, size: showsSizes ? group.size : nil, items: group.items, selection: $model.selection)
              LazyVStack(spacing: 1) {
                ForEach(group.items) { ItemRow(item: $0, selection: $model.selection, showsSize: showsSizes) }
              }
            }
          }
        }
        .padding(.horizontal, 28).padding(.bottom, 24)
      }
      HStack(spacing: 12) {
        Text("\(model.selected.count) of \(model.items.count) selected").foregroundStyle(Theme.muted)
        Spacer()
        if showsSizes { Text(model.selectedSize.asSize).font(.heading).tracking(-0.4).monospacedDigit() }
        Button(showsSizes ? "Clean" : "Remove") { isConfirming = true }.buttonStyle(PrimaryButton()).disabled(model.selection.isEmpty)
      }
      .padding(.horizontal, 28).padding(.vertical, 14).background(Theme.sidebar)
    }
  }

  /// Background items are tiny files, so their size says nothing.
  private var showsSizes: Bool { model.page != .startup }

  private var subtitle: String {
    switch model.page {
    case .leftovers: "Files from apps you've already deleted"
    case .developer: "Build folders, package caches and Docker"
    case .general: "App caches, logs, installers and large files"
    case .startup: "Programs that start on their own"
    case .apps, .disk, .about: ""
    }
  }

  private var emptyMessage: String {
    switch model.page {
    case .leftovers: "The apps you deleted left nothing behind."
    case .startup: "No background items are installed."
    default: "Your Mac is already tidy here."
    }
  }

  private var confirmation: String {
    let permanent = model.selected.filter { $0.method != .trash }.count
    let trashed = model.selected.count - permanent
    return [
      trashed > 0 ? "\(trashed) will move to the Trash, where you can restore them." : nil,
      permanent > 0 ? "\(permanent) will be deleted permanently." : nil,
    ].compactMap { $0 }.joined(separator: " ")
  }
}

private struct GroupHeader: View {
  let name: String
  let size: Int64?
  let items: [CleanItem]
  @Binding var selection: Set<CleanItem.ID>

  var body: some View {
    let ids = Set(items.map(\.id))
    let isAll = ids.isSubset(of: selection)
    HStack {
      SectionLabel(name)
      if let size { Text(size.asSize).font(.number).foregroundStyle(Theme.muted) }
      Spacer()
      Button(isAll ? "Select none" : "Select all") {
        if isAll { selection.subtract(ids) } else { selection.formUnion(ids) }
      }
      .buttonStyle(.plain).font(.small).foregroundStyle(Theme.muted)
      .accessibilityLabel(isAll ? "Select none in \(name)" : "Select all in \(name)")
    }
    .padding(.horizontal, 12)
  }
}

struct ItemRow: View {
  let item: CleanItem
  @Binding var selection: Set<CleanItem.ID>
  var showsSize = true
  @State private var isHovering = false

  var body: some View {
    let isOn = Binding(
      get: { selection.contains(item.id) },
      set: { if $0 { selection.insert(item.id) } else { selection.remove(item.id) } })
    HStack(spacing: 14) {
      Toggle(item.title, isOn: isOn).toggleStyle(.checkbox).labelsHidden()
        .accessibilityHint([item.detail, item.warning ?? ""].joined(separator: ". "))
      HStack(spacing: 14) {
        VStack(alignment: .leading, spacing: 2) {
          Text(item.title).font(.strong).lineLimit(1)
          Text(item.detail).font(.small).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
          if let warning = item.warning { Text(warning).font(.small).foregroundStyle(Theme.accent).lineLimit(1) }
        }
        Spacer(minLength: 12)
        if let lastUsed = item.lastUsed {
          Text(lastUsed.formatted(.relative(presentation: .named))).font(.small).foregroundStyle(Theme.muted)
        }
        if showsSize { Text(item.size.asSize).font(.number).frame(width: 84, alignment: .trailing) }
      }
      .accessibilityHidden(true)
    }
    .padding(.horizontal, 12).padding(.vertical, 8)
    .background(isHovering ? Theme.hover : Theme.surface)
    .contentShape(Rectangle()).onTapGesture { isOn.wrappedValue.toggle() }
    .onHover { isHovering = $0 }
    .help(item.paths.map(\.path).joined(separator: "\n"))
    .contextMenu {
      if !item.paths.isEmpty {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(item.paths) }
        Button("Copy path") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(item.paths.map(\.path).joined(separator: "\n"), forType: .string)
        }
      }
    }
  }
}

struct ReportView: View {
  let report: RemovalReport
  @SwiftUI.Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(report.removed.isEmpty ? "Nothing was removed" : "Removed \(report.size.asSize)").font(.heading).tracking(-0.4)
      if !report.removed.isEmpty {
        Text("\(report.removed.count) items are gone. Space used by items in the Trash is freed when you empty it.")
          .foregroundStyle(Theme.muted)
      }
      if !report.failures.isEmpty {
        SectionLabel("Not removed")
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(report.failures.enumerated()), id: \.offset) { _, failure in
              VStack(alignment: .leading, spacing: 2) {
                Text(failure.name).font(.strong)
                Text(failure.reason).font(.small).foregroundStyle(Theme.muted)
              }
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 220)
      }
      HStack {
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
      }
    }
    .font(.body).foregroundStyle(Theme.ink).padding(24).frame(width: 440).background(Theme.background)
  }
}

private struct ProjectFoldersMenu: View {
  let onChange: () -> Void

  var body: some View {
    Menu("Project folders") {
      ForEach(Environment.current.projectFolders, id: \.path) { folder in
        Button("Stop scanning \(folder.lastPathComponent)") {
          Environment.current.projectFolders = Environment.current.projectFolders.filter { $0 != folder }
          onChange()
        }
      }
      Divider()
      Button("Add folder…", action: add)
    }
    .menuStyle(.button).buttonStyle(QuietButton()).fixedSize()
  }

  private func add() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = true
    panel.prompt = "Add"
    guard panel.runModal() == .OK else { return }
    let current = Environment.current.projectFolders
    Environment.current.projectFolders = current + panel.urls.filter { !current.contains($0) }
    onChange()
  }
}
