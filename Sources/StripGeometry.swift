import CoreGraphics

/// Where the tabs and the [+] button sit in a tab strip, in flipped coordinates.
struct StripGeometry {
  static let pad: CGFloat = 4
  static let maxTabWidth: CGFloat = 200
  static let plusWidth: CGFloat = 24

  let count: Int
  let width: CGFloat
  let height: CGFloat

  /// Each tab's slot width: up to 200, narrower when the tabs and [+] would overflow.
  var tabWidth: CGFloat {
    min(Self.maxTabWidth, (width - Self.pad * 2 - Self.plusWidth) / CGFloat(max(1, count)))
  }

  var tabs: [CGRect] {
    (0..<count).map { CGRect(x: Self.pad + CGFloat($0) * tabWidth, y: 3, width: tabWidth - 1, height: height - 3) }
  }

  var plus: CGRect {
    CGRect(x: Self.pad + CGFloat(count) * tabWidth, y: 3, width: Self.plusWidth, height: height - 6)
  }

  /// The slot a dragged tab whose middle is at `x` moves to.
  func slot(at x: CGFloat) -> Int {
    max(0, min(count - 1, Int(((x - Self.pad) / tabWidth).rounded(.down))))
  }
}
