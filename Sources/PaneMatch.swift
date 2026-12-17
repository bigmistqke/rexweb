import CoreGraphics

/// Pairs browser panes with the text areas Rex shows in its Accessibility tree, by where they sit on screen.
enum PaneMatch {
  /// How far, summed over the four edges in points, a text area may sit from a block's expected body and still be its.
  static let tolerance: CGFloat = 60

  /// The text area that shows a pane: the nearest one whose group carries one of the pane's `labels`.
  /// Rex reuses its text areas for other panes when a tab or pane switches, so position alone can point at another pane.
  /// With no label yet, the nearest within `tolerance` of the body Rex's layout gives the pane. nil when none shows it.
  static func pick(labels: [String], expected: CGRect, candidates: [(description: String, frame: CGRect)]) -> Int? {
    let pool = candidates.enumerated().filter { _, c in
      labels.isEmpty ? distance(c.frame, expected) <= tolerance : carries(c.description, labels: labels)
    }
    return pool.min { distance($0.element.frame, expected) < distance($1.element.frame, expected) }?.offset
  }

  /// Whether a text area's group `description` is one of the pane's labels. Without labels, any is.
  static func carries(_ description: String, labels: [String]) -> Bool {
    labels.isEmpty || labels.contains(description)
  }

  static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
    abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.maxX - b.maxX) + abs(a.maxY - b.maxY)
  }

  /// A screen rect with its origin at the top left, as Accessibility and the window server give it, in AppKit's bottom-left coordinates.
  static func nsRect(fromScreen r: CGRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
  }
}
