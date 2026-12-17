import SwiftUI
import UnkeepCore

struct AppsView: View {
  private enum Order: String, CaseIterable {
    case size = "Size"
    case name = "Name"
    case lastUsed = "Last used"
  }

  @SwiftUI.Environment(Store.self) private var store
  @State private var search = ""
  @State private var order = Order.size
  @State private var chosen: InstalledApp? = {
    #if DEBUG
      if Sample.isOn { return Sample.apps[1].app }
    #endif
    return nil
  }()

  private var apps: [InstalledApp] {
    let found = store.apps.filter { $0.matches(search) }
    return switch order {
    case .name: found
    case .size: found.sorted { store.appSizes[$0.id, default: 0] > store.appSizes[$1.id, default: 0] }
    case .lastUsed: found.sorted { $0.lastUsed ?? .distantPast < $1.lastUsed ?? .distantPast }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      PageHeader(title: "Apps", subtitle: "Uninstall an app and everything it leaves behind") {
        SearchField(text: $search)
        Menu("Sort: \(order.rawValue)") {
          ForEach(Order.allCases, id: \.self) { option in Button(option.rawValue) { order = option } }
        }
        .menuStyle(.button).buttonStyle(QuietButton()).fixedSize()
      }
      if store.isLoadingApps {
        BusyView(message: "Finding your apps…")
      } else if apps.isEmpty {
        MessageView(symbol: "magnifyingglass", title: "No apps found", message: "No app matches “\(search)”. Try another name.")
      } else {
        HStack(alignment: .top, spacing: 0) {
          ScrollView {
            LazyVStack(spacing: 1) {
              ForEach(apps) { app in
                AppRow(app: app, size: store.appSizes[app.id], isCurrent: chosen == app) { chosen = app }
              }
            }
            .padding(.leading, 28).padding(.trailing, 14).padding(.bottom, 24)
          }
          .frame(width: 340)
          // Back to the top when the order changes: a scroll view follows its first row, wherever sorting moves it.
          .id("\(order.rawValue) \(store.appSizes.isEmpty)")
          if let chosen {
            AppDetail(app: chosen) { self.chosen = nil }.id(chosen.id)
          } else {
            MessageView(
              symbol: "square.grid.2x2", title: "Choose an app",
              message: "You'll see every file it stored on this Mac before anything is removed.")
          }
        }
      }
    }
  }
}

private struct SearchField: View {
  @Binding var text: String
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted).accessibilityHidden(true)
      TextField("Search", text: $text).textFieldStyle(.plain).focused($isFocused).onExitCommand { text = "" }
      if !text.isEmpty {
        Button { text = "" } label: { Image(systemName: "xmark").foregroundStyle(Theme.muted) }
          .buttonStyle(.plain).accessibilityLabel("Clear search")
      }
    }
    .padding(.horizontal, 10).frame(width: 200, height: 34).background(Theme.surface)
    .overlay { if isFocused { Rectangle().strokeBorder(Theme.accent) } }
    // A plain text field only takes clicks on its line of text, not on the box around it.
    .contentShape(Rectangle()).onTapGesture { isFocused = true }
    .background {
      Button("Search") { isFocused = true }.keyboardShortcut("f").hidden().accessibilityHidden(true)
    }
  }
}

private struct AppRow: View {
  let app: InstalledApp
  let size: Int64?
  let isCurrent: Bool
  let action: () -> Void
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 28, height: 28)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 1) {
          Text(app.name).font(.strong).lineLimit(1)
          Text(app.lastUsed.map { "Used \($0.formatted(.relative(presentation: .named)))" } ?? "Last use unknown")
            .font(.small).foregroundStyle(Theme.muted).lineLimit(1)
        }
        Spacer(minLength: 8)
        Text(size?.asSize ?? "…").font(.number).foregroundStyle(Theme.muted)
      }
      .padding(.horizontal, 10).frame(height: 46)
      .background(isCurrent ? Theme.accent.opacity(0.12) : isHovering ? Theme.hover : Theme.surface)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain).onHover { isHovering = $0 }
    .accessibilityAddTraits(isCurrent ? .isSelected : [])
  }
}

private struct AppDetail: View {
  let app: InstalledApp
  let onRemoved: () -> Void
  @SwiftUI.Environment(Store.self) private var store
  @State private var leftovers: [CleanItem]?
  @State private var selection: Set<CleanItem.ID> = []
  @State private var isConfirming = false
  @State private var isRemoving = false
  @State private var report: RemovalReport?

  private var appSize: Int64 { store.appSizes[app.id] ?? 0 }
  private var selected: [CleanItem] { (leftovers ?? []).filter { selection.contains($0.id) } }
  private var total: Int64 { selected.reduce(appSize) { $0 + $1.size } }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          HStack(spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 52, height: 52)
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
              Text(app.name).font(.heading).tracking(-0.4)
              Text("\(app.version)  \(app.bundleID)").font(.number).foregroundStyle(Theme.muted).textSelection(.enabled)
            }
          }
          if let leftovers {
            if leftovers.isEmpty { Text("No other files found for this app.").foregroundStyle(Theme.muted) }
            ForEach(Dictionary(grouping: leftovers, by: \.group).sorted { $0.key < $1.key }, id: \.key) { group, items in
              VStack(alignment: .leading, spacing: 6) {
                SectionLabel(group)
                VStack(spacing: 1) { ForEach(items) { ItemRow(item: $0, selection: $selection) } }
              }
            }
          } else {
            HStack(spacing: 10) {
              ProgressView().controlSize(.small)
              Text("Finding its files…").foregroundStyle(Theme.muted)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14).padding(.trailing, 28)
        .padding(.bottom, 24)
      }
      HStack(spacing: 12) {
        Text(isRemoving ? "Removing…" : "App and \(selected.count) of \(leftovers?.count ?? 0) leftovers")
          .foregroundStyle(Theme.muted)
        Spacer()
        Text(total.asSize).font(.heading).tracking(-0.4).monospacedDigit()
        Button("Uninstall") { isConfirming = true }.buttonStyle(PrimaryButton())
          .disabled(leftovers == nil || isRemoving)
      }
      .padding(.leading, 14).padding(.trailing, 28).padding(.vertical, 14).background(Theme.sidebar)
    }
    .task {
      #if DEBUG
        if Sample.isOn {
          (leftovers, selection) = (Sample.leftovers, Set(Sample.leftovers.filter(\.isPreselected).map(\.id)))
          return
        }
      #endif
      let app = app
      let installed = store.apps
      let found = await Task.detached(priority: .userInitiated) {
        LeftoverFinder(installed: installed).leftovers(of: app)
      }.value
      guard !Task.isCancelled else { return }
      selection = Set(found.filter(\.isPreselected).map(\.id))
      leftovers = found
    }
    .confirmationDialog("Uninstall \(app.name)?", isPresented: $isConfirming) {
      Button("Uninstall", role: .destructive) { Task { await uninstall() } }
    } message: {
      Text("\(app.name) will quit. The app and \(selected.count) leftovers move to the Trash, where you can restore them.")
    }
    .sheet(isPresented: Binding(get: { report != nil }, set: { if !$0 { finish() } })) {
      if let report { ReportView(report: report) }
    }
  }

  private func uninstall() async {
    #if DEBUG
      if Sample.isOn { return }  // Sample apps share their paths with real ones.
    #endif
    isRemoving = true
    let (app, size, chosen) = (app, appSize, selected)
    report = await Task.detached(priority: .userInitiated) {
      Remover().uninstall(app, size: size, leftovers: chosen)
    }.value
    isRemoving = false
  }

  private func finish() {
    let removed = report?.removed ?? []
    report = nil
    leftovers?.removeAll { removed.contains($0.id) }
    guard !removed.isEmpty else { return }
    store.refreshDisk()
    Task { await store.loadApps() }
    if !FileManager.default.fileExists(atPath: app.url.path) { onRemoved() }
  }
}
