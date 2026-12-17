import CoreGraphics
import Foundation

func paneMatchTests() {
  let develop = CGRect(x: 8, y: 112, width: 1200, height: 852)
  let browser = CGRect(x: 1216, y: 112, width: 695, height: 852)

  expect(
    PaneMatch.match(expected: ["block:web": CGRect(x: 1214, y: 112, width: 697, height: 852)], candidates: [develop, browser]),
    ["block:web": 1],
    "a block takes the Accessibility text area nearest the body Rex's layout gives it"
  )
  expect(
    PaneMatch.match(expected: ["block:a": browser, "block:b": browser.offsetBy(dx: 3, dy: 0)], candidates: [browser]),
    ["block:a": 0],
    "each text area goes to one block at most, the nearest"
  )
  expect(
    PaneMatch.match(expected: ["block:web": CGRect(x: 1600, y: 500, width: 300, height: 200)], candidates: [develop, browser]),
    [:],
    "a block with no text area near it gets none, so it keeps following Rex's layout"
  )
  expect(
    PaneMatch.nsRect(fromScreen: browser, primaryHeight: 1080),
    CGRect(x: 1216, y: 1080 - 964, width: 695, height: 852),
    "an Accessibility frame, top-left based, turns into an AppKit frame, bottom-left based"
  )
}
