import CoreGraphics

/// Pairs browser panes with the text areas Rex shows in its Accessibility tree, by where they sit on screen.
enum PaneMatch {
  /// How far, summed over the four edges in points, a text area may sit from a block's expected body and still be its.
  static let tolerance: CGFloat = 60

  /// Each block's candidate index: the nearest one to its expected body, each candidate used at most once.
  static func match(expected: [String: CGRect], candidates: [CGRect]) -> [String: Int] {
    var pairs: [(block: String, index: Int, distance: CGFloat)] = []
    for (block, want) in expected {
      for (i, c) in candidates.enumerated() {
        let d = abs(c.minX - want.minX) + abs(c.minY - want.minY) + abs(c.maxX - want.maxX) + abs(c.maxY - want.maxY)
        if d <= tolerance { pairs.append((block, i, d)) }
      }
    }
    var result: [String: Int] = [:]
    var used = Set<Int>()
    for p in pairs.sorted(by: { $0.distance < $1.distance }) where result[p.block] == nil && !used.contains(p.index) {
      result[p.block] = p.index
      used.insert(p.index)
    }
    return result
  }

  /// A screen rect with its origin at the top left, as Accessibility and the window server give it, in AppKit's bottom-left coordinates.
  static func nsRect(fromScreen r: CGRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
  }
}
