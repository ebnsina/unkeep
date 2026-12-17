import SwiftUI
import UnkeepCore

// SwiftUI has its own `Environment`; in this target the name means Unkeep's.
typealias Environment = UnkeepCore.Environment

@main struct UnkeepApp: App {
  @State private var store = Store()
  @AppStorage(Store.menuBarSetting) private var showsMenuBarItem = true

  init() {
    // The Info.plist font setting skips .woff2 files, but registering them here works.
    let fonts = Bundle.main.urls(forResourcesWithExtension: "woff2", subdirectory: "Fonts") ?? []
    CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
    #if DEBUG
      Sample.applyAppearance()
    #endif
  }

  var body: some Scene {
    Window("Unkeep", id: "main") {
      RootView().environment(store).frame(minWidth: 900, minHeight: 560)
    }
    .defaultSize(width: 1120, height: 720)
    .windowStyle(.hiddenTitleBar)
    .commands {
      CommandGroup(replacing: .appInfo) { Button("About Unkeep") { store.page = .about } }
    }

    MenuBarExtra(isInserted: $showsMenuBarItem) {
      MenuContent().environment(store)
    } label: {
      Image(systemName: "internaldrive")
      Text(store.freeSpace.asSize)
    }
  }
}

private struct MenuContent: View {
  @SwiftUI.Environment(Store.self) private var store
  @SwiftUI.Environment(\.openWindow) private var openWindow
  @AppStorage(Store.menuBarSetting) private var showsMenuBarItem = true

  private var isScanning: Bool {
    [.developer, .general].contains { store.cleanups[$0]?.phase == .scanning }
  }

  var body: some View {
    Text("\(store.freeSpace.asSize) free of \(store.totalSpace.asSize)").onAppear { store.refreshDisk() }
    if isScanning {
      Text("Scanning…")
    } else if store.readyToClean > 0 {
      Button("Review \(store.readyToClean.asSize) to clean") { open(.developer) }
    }
    Button("Quick scan") { Task { await store.quickScan() } }.disabled(isScanning)
    Divider()
    Button("Open Unkeep") { open(store.page) }
    Button("Hide from menu bar") { showsMenuBarItem = false }
    Button("Quit Unkeep") { NSApp.terminate(nil) }.keyboardShortcut("q")
  }

  private func open(_ page: Page) {
    store.page = page
    openWindow(id: "main")
    NSApp.activate()
  }
}
