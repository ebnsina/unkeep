import SwiftUI
import UnkeepCore

struct AboutView: View {
  @SwiftUI.Environment(Store.self) private var store
  @State private var hasCopied = false
  @AppStorage(Store.menuBarSetting) private var showsMenuBarItem = true

  private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  private let command =
    "sudo mkdir -p /usr/local/bin && sudo ln -sf '\(Bundle.main.bundlePath)/Contents/Helpers/unkeep' /usr/local/bin/unkeep"

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        HStack(spacing: 18) {
          Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            Text("Unkeep").font(.pageTitle).tracking(-0.9).accessibilityAddTraits(.isHeader)
            Text("Version \(version)").font(.number).foregroundStyle(Theme.muted).textSelection(.enabled)
            Text("Made by Ebn Sina").foregroundStyle(Theme.muted)
          }
        }
        VStack(alignment: .leading, spacing: 1) {
          AboutRow(symbol: "lock", title: "Private", detail: "No account, no tracking, no network connections.")
          AboutRow(
            symbol: "internaldrive", title: "Full Disk Access",
            detail: store.hasFullDiskAccess
              ? "On. Unkeep can find every leftover." : "Off. Some files stay hidden until you turn it on."
          ) {
            if !store.hasFullDiskAccess {
              Button("Open Settings") { Store.openPrivacySettings() }.buttonStyle(QuietButton())
            }
          }
          AboutRow(symbol: "menubar.rectangle", title: "Menu bar", detail: "Free space and a quick scan, at the top of your screen.") {
            Toggle("Show in the menu bar", isOn: $showsMenuBarItem).toggleStyle(.switch).labelsHidden()
          }
          AboutRow(
            symbol: "terminal", title: "The unkeep command", detail: "Paste this into Terminal once to turn it on."
          ) {
            Button(hasCopied ? "Copied" : "Copy Install Command") {
              NSPasteboard.general.clearContents()
              hasCopied = NSPasteboard.general.setString(command, forType: .string)
            }.buttonStyle(QuietButton())
          }
        }
        HStack(spacing: 20) {
          Link("Website", destination: URL(string: "https://ebnsina.github.io/unkeep/")!)
          Link("Source code", destination: URL(string: "https://github.com/ebnsina/unkeep")!)
          Link("Report a problem", destination: URL(string: "https://github.com/ebnsina/unkeep/issues")!)
        }
        .font(.strong)
      }
      .frame(maxWidth: .infinity, alignment: .leading).padding(28)
    }
  }
}

private struct AboutRow<Action: View>: View {
  let symbol: String
  let title: String
  let detail: String
  @ViewBuilder var action: Action

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: symbol).frame(width: 18).foregroundStyle(Theme.accent).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.strong)
        Text(detail).font(.small).foregroundStyle(Theme.muted)
      }
      Spacer(minLength: 12)
      action
    }
    .padding(.horizontal, 14).frame(minHeight: 58).background(Theme.surface)
  }
}

extension AboutRow where Action == EmptyView {
  init(symbol: String, title: String, detail: String) {
    self.init(symbol: symbol, title: title, detail: detail) { EmptyView() }
  }
}
