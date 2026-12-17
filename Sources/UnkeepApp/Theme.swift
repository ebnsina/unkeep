import AppKit
import SwiftUI

/// Colors follow sinaui's monochrome theme, with a blue accent.
enum Theme {
  static let background = color(light: 0xFFFFFF, dark: 0x1B1D1E)
  static let sidebar = color(light: 0xF7F7F7, dark: 0x17191A)
  static let ink = color(light: 0x0F0F10, dark: 0xECEEEE)
  static let muted = color(light: 0x5C5C5C, dark: 0xAEB3B4)
  static let accent = color(light: 0x175EE8, dark: 0x6FA2FF)
  /// Dark enough for white text in both themes.
  static let accentFill = color(light: 0x175EE8, dark: 0x2669ED)
  static let surface = ink.opacity(0.045)
  static let hover = ink.opacity(0.08)

  private static func color(light: Int, dark: Int) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
          blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
      })
  }
}

extension Font {
  static let pageTitle = named("FunnelDisplay-Light_Bold", 30, .bold)
  static let heading = named("FunnelDisplay-Light_Bold", 20, .bold)
  static let body = named("TimelessSans-GroteskRegular", 14, .regular, system: 13)
  static let strong = named("TimelessSans-GroteskSemibold", 14, .semibold, system: 13)
  static let small = named("TimelessSans-GroteskRegular", 12, .regular, system: 11.5)
  static let number = named("IBMPlexMono-Regular", 12.5, .regular)
  static let label = named("IBMPlexMono-Medium", 10.5, .medium)

  /// Uses the system font when a font isn't there: Timeless is licensed, so public builds leave it out.
  private static func named(_ name: String, _ size: CGFloat, _ weight: Weight, system: CGFloat? = nil) -> Font {
    NSFont(name: name, size: size) == nil ? .system(size: system ?? size, weight: weight) : .custom(name, size: size)
  }
}

struct SectionLabel: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).font(.label).tracking(1.4).textCase(.uppercase).foregroundStyle(Theme.muted)
  }
}

struct PrimaryButton: ButtonStyle {
  @SwiftUI.Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.strong).foregroundStyle(.white)
      .padding(.horizontal, 16).frame(height: 34)
      .background(Theme.accentFill.opacity(isEnabled ? 1 : 0.4))
      .pressable(configuration.isPressed)
  }
}

struct QuietButton: ButtonStyle {
  @SwiftUI.Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.body).foregroundStyle(Theme.ink.opacity(isEnabled ? 1 : 0.4))
      .padding(.horizontal, 12).frame(height: 34).background(Theme.surface)
      .pressable(configuration.isPressed)
  }
}

extension View {
  fileprivate func pressable(_ isPressed: Bool) -> some View {
    contentShape(Rectangle()).scaleEffect(isPressed ? 0.97 : 1)
      .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.14), value: isPressed)
  }
}

struct PageHeader<Actions: View>: View {
  let title: String
  let subtitle: String
  @ViewBuilder let actions: Actions

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.pageTitle).tracking(-0.9).accessibilityAddTraits(.isHeader)
        Text(subtitle).font(.body).foregroundStyle(Theme.muted)
      }
      Spacer(minLength: 16)
      actions
    }
    .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 16)
  }
}

struct MessageView: View {
  let symbol: String
  let title: String
  let message: String

  var body: some View {
    VStack(spacing: 10) {
      Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(Theme.muted)
        .accessibilityHidden(true)
      Text(title).font(.heading).tracking(-0.4)
      Text(message).font(.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 380)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity).padding(40)
  }
}

struct BusyView: View {
  let message: String
  var body: some View {
    VStack(spacing: 14) {
      ProgressView().controlSize(.small)
      Text(message).font(.body).foregroundStyle(Theme.muted)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

extension Int64 {
  var asSize: String { formatted(.byteCount(style: .file, spellsOutZero: false)) }
}
