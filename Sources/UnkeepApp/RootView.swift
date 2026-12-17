import SwiftUI
import UnkeepCore

struct RootView: View {
  @SwiftUI.Environment(Store.self) private var store
  @State private var usesKeyboard = false
  @State private var tabMonitor: Any?

  var body: some View {
    HStack(spacing: 0) {
      Sidebar().frame(width: 212)
      VStack(spacing: 0) {
        if store.hasFullDiskAccess {
          Color.clear.frame(height: 24)  // Keeps controls out from under the window's title bar.
        } else {
          AccessNotice()
        }
        switch store.page {
        case .apps: AppsView()
        case .disk: DiskMapView()
        case .about: AboutView()
        default: if let model = store.cleanups[store.page] { CleanupView(model: model).id(store.page) }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .font(.body).foregroundStyle(Theme.ink).background(Theme.background).tint(Theme.accent)
    .ignoresSafeArea(edges: .top)
    .task { await store.loadApps() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      store.refreshDisk()
    }
    // macOS focuses the first button when a window opens. Show the focus ring only to people who use Tab.
    .focusEffectDisabled(!usesKeyboard)
    .onAppear {
      guard tabMonitor == nil else { return }
      tabMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
        if event.specialKey == .tab || event.specialKey == .backTab { usesKeyboard = true }
        return event
      }
    }
  }
}

private struct Sidebar: View {
  @SwiftUI.Environment(Store.self) private var store

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("Unkeep").font(.heading).tracking(-0.5).padding(.horizontal, 20).padding(.top, 48).padding(.bottom, 16)
      ForEach(Array(Page.allCases.enumerated()), id: \.element) { index, page in
        if page == .about { Spacer() }
        SidebarItem(page: page, isCurrent: store.page == page) { store.page = page }
          .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
      }
      VStack(alignment: .leading, spacing: 8) {
        SectionLabel("Free space")
        Text(store.freeSpace.asSize).font(.heading).tracking(-0.4)
        let used = 1 - Double(store.freeSpace) / Double(store.totalSpace)
        GeometryReader { proxy in
          ZStack(alignment: .leading) {
            Theme.hover
            Theme.accent.frame(width: proxy.size.width * used)
          }
        }
        .frame(height: 4)
        .accessibilityElement().accessibilityLabel("Disk \(used.formatted(.percent.precision(.fractionLength(0)))) full")
        Text("of \(store.totalSpace.asSize)").font(.number).foregroundStyle(Theme.muted)
      }
      .padding(20)
    }
    .frame(maxHeight: .infinity).background(Theme.sidebar)
  }
}

private struct SidebarItem: View {
  let page: Page
  let isCurrent: Bool
  let action: () -> Void
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: page.symbol).frame(width: 18).foregroundStyle(isCurrent ? Theme.accent : Theme.muted)
        Text(page.title).font(isCurrent ? .strong : .body)
        Spacer()
      }
      .padding(.horizontal, 20).frame(height: 34)
      .background(isCurrent ? Theme.accent.opacity(0.1) : isHovering ? Theme.surface : .clear)
      .overlay(alignment: .leading) {
        if isCurrent {
          UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3)
            .fill(Theme.accent).frame(width: 3, height: 18)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain).onHover { isHovering = $0 }
    .accessibilityAddTraits(isCurrent ? .isSelected : [])
  }
}

private struct AccessNotice: View {
  /// System Settings lists the Applications folder first, so an app kept elsewhere looks missing there.
  private let isInstalled = Bundle.main.bundlePath.hasPrefix("/Applications/")

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: "lock").foregroundStyle(Theme.accent).padding(.top, 2).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text(isInstalled ? "Unkeep can't see everything yet" : "Move Unkeep to Applications first").font(.strong)
          Text(
            isInstalled
              ? "macOS hides other apps' files until you allow it. Nothing leaves your Mac."
              : "Quit Unkeep, drag it into your Applications folder, then open it from there."
          ).font(.small).foregroundStyle(Theme.muted)
        }
        if isInstalled {
          VStack(alignment: .leading, spacing: 5) {
            step(1, "Choose Open Settings, then click **Full Disk Access**.")
            step(2, "Turn on **Unkeep**. Not in the list? Choose Show in Finder and drag Unkeep into it.")
            step(3, "Choose Reopen Unkeep. If this message stays, remove Unkeep from the list and add it again.")
          }
        }
      }
      Spacer(minLength: 12)
      VStack(alignment: .trailing, spacing: 8) {
        if isInstalled { Button("Open Settings") { Store.openPrivacySettings() }.buttonStyle(PrimaryButton()) }
        HStack(spacing: 8) {
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
          if isInstalled {
            Button("Reopen Unkeep") { Store.reopen() }
          } else {
            Button("Quit") { NSApp.terminate(nil) }
          }
        }
        .buttonStyle(QuietButton())
      }
      .fixedSize()
    }
    .padding(.horizontal, 28).padding(.top, 36).padding(.bottom, 14).background(Theme.accent.opacity(0.08))
  }

  private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text("\(number)").font(.number).foregroundStyle(Theme.accent)
      Text(text).font(.small).fixedSize(horizontal: false, vertical: true)
    }
  }
}
