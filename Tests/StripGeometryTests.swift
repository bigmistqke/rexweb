import CoreGraphics
import Foundation

func stripGeometryTests() {
  let one = StripGeometry(count: 1, width: 600, height: 28)
  expect(one.tabs, [CGRect(x: 4, y: 3, width: 199, height: 25)], "a single tab keeps its full width of 200")
  expect(one.plus, CGRect(x: 204, y: 3, width: 24, height: 22), "[+] sits right after the last tab")

  let crowded = StripGeometry(count: 10, width: 600, height: 28)
  expect(crowded.plus.maxX <= 600 - 4, true, "with many tabs they narrow, so [+] still fits inside the strip")
  expect(crowded.tabs.last.map { $0.maxX + 1 }, crowded.plus.minX, "and [+] follows the last tab")

  expect(crowded.slot(at: 4), 0, "a drag at the strip's left edge lands in the first slot")
  expect(crowded.slot(at: crowded.tabs[3].midX), 3, "a drag over a tab lands in that tab's slot")
  expect(crowded.slot(at: crowded.plus.midX), 9, "a drag over [+] lands in the last slot")
}
