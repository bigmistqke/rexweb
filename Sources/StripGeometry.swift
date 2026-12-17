import CoreGraphics

/// Where the tabs and the [+] button sit in a tab strip, in flipped coordinates.
struct StripGeometry {
  static let pad: CGFloat = 4
  static let maxTabWidth: CGFloat = 200
  static let glyph: CGFloat = 9
  /// The gap between the × and its tab's right edge, and between the last tab and the +.
  static let glyphGap: CGFloat = 8.5
  static let plusWidth: CGFloat = glyphGap * 2 + glyph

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

  /// A tab's ×, in the tab's own coordinates.
  static func closeGlyph(inTabOf size: CGSize) -> CGRect {
    CGRect(x: size.width - glyphGap - glyph, y: (size.height - glyph) / 2, width: glyph, height: glyph)
  }

  /// The [+] button: from the last tab's edge, as tall as a tab.
  var plus: CGRect {
    CGRect(x: tabs.last?.maxX ?? Self.pad, y: 3, width: Self.plusWidth, height: height - 3)
  }

  var plusGlyph: CGRect {
    CGRect(x: plus.minX + Self.glyphGap, y: plus.minY + (plus.height - Self.glyph) / 2, width: Self.glyph, height: Self.glyph)
  }

  /// The slot a dragged tab whose middle is at `x` moves to.
  func slot(at x: CGFloat) -> Int {
    max(0, min(count - 1, Int(((x - Self.pad) / tabWidth).rounded(.down))))
  }
}
