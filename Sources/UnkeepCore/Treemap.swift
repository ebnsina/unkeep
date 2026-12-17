import CoreGraphics

public enum Treemap {
  /// One rectangle per size, with matching areas. Sizes must be largest first.
  public static func layout(_ sizes: [Int64], in rect: CGRect) -> [CGRect] {
    guard sizes.count > 1 else { return sizes.isEmpty ? [] : [rect] }
    let total = sizes.reduce(0, +)
    guard total > 0 else { return sizes.map { _ in .zero } }
    // Split into two groups of similar weight along the longer side, then repeat in each.
    var count = 1
    var weight = sizes[0]
    while count < sizes.count - 1, weight + sizes[count] <= total / 2 {
      weight += sizes[count]
      count += 1
    }
    let share = CGFloat(weight) / CGFloat(total)
    let (first, second) =
      rect.width >= rect.height
      ? rect.divided(atDistance: rect.width * share, from: .minXEdge)
      : rect.divided(atDistance: rect.height * share, from: .minYEdge)
    return layout(Array(sizes[..<count]), in: first) + layout(Array(sizes[count...]), in: second)
  }
}
