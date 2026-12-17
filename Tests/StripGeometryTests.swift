import CoreGraphics
import Foundation

func stripGeometryTests() {
  let one = StripGeometry(count: 1, width: 600, height: 28)
  expect(one.tabs, [CGRect(x: 4, y: 3, width: 199, height: 25)], "a single tab keeps its full width of 200")
  let tab = one.tabs[0]
  let close = StripGeometry.closeGlyph(inTabOf: tab.size).offsetBy(dx: tab.minX, dy: tab.minY)
  expect(one.plusGlyph.midY, close.midY, "the + is centred on the same line as the tab's ×")
  expect(one.plusGlyph.size, close.size, "the + is the same size as the ×")
  expect(one.plusGlyph.minX - tab.maxX, tab.maxX - close.maxX, "the + sits as far after the last tab as the × sits inside its tab's edge")
  expect(one.plus.contains(one.plusGlyph), true, "the [+] button holds its glyph")
  expect(one.plus.minX, tab.maxX, "the [+] button starts where the last tab ends")

  let crowded = StripGeometry(count: 10, width: 600, height: 28)
  expect(crowded.plus.maxX <= 600 - 4, true, "with many tabs they narrow, so [+] still fits inside the strip")
  expect(crowded.tabs.last.map(\.maxX), crowded.plus.minX, "and [+] follows the last tab")

  expect(crowded.slot(at: 4), 0, "a drag at the strip's left edge lands in the first slot")
  expect(crowded.slot(at: crowded.tabs[3].midX), 3, "a drag over a tab lands in that tab's slot")
  expect(crowded.slot(at: crowded.plus.midX), 9, "a drag over [+] lands in the last slot")
}
