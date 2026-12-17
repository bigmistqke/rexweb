import CoreGraphics
import Foundation

func paneMatchTests() {
  let browser = CGRect(x: 1216, y: 112, width: 695, height: 852)

  expect(
    PaneMatch.nsRect(fromScreen: browser, primaryHeight: 1080),
    CGRect(x: 1216, y: 1080 - 964, width: 695, height: 852),
    "an Accessibility frame, top-left based, turns into an AppKit frame, bottom-left based"
  )
}

func paneIdentityTests() {
  let left = CGRect(x: 25, y: 120, width: 948, height: 852)
  let right = CGRect(x: 981, y: 120, width: 948, height: 852)
  let full = CGRect(x: 25, y: 120, width: 1904, height: 852)
  let page = ["#8723 - eye: an agent's audit of a run"]

  expect(
    PaneMatch.pick(labels: page, expected: right, candidates: [("develop", left), ("#8723 - eye: an agent's audit of a run", right)]),
    1,
    "a pane takes the text area whose group carries its label"
  )
  expect(
    PaneMatch.pick(labels: page, expected: right, candidates: [("develop", left), ("#8723 - eye: an agent's audit of a run", left.offsetBy(dx: 0, dy: 0))]),
    1,
    "its label wins over a stale layout, as during a drag"
  )
  expect(
    PaneMatch.pick(labels: page, expected: right, candidates: [("Claude Code ~/rg/develop", full)]),
    nil,
    "after a switch to a tab without the pane, Rex reuses the text area for another pane: none carries the label, so the pane hides"
  )
  expect(
    PaneMatch.pick(labels: page, expected: right, candidates: [("zsh ~/rg/develop", left), ("zsh ~", right)]),
    nil,
    "a tab whose panes sit where this one did still isn't this pane's tab"
  )
  expect(
    PaneMatch.pick(labels: [], expected: right, candidates: [("develop", left), ("browser", right)]),
    1,
    "a pane with no label yet falls back to the text area nearest its layout"
  )
  expect(
    PaneMatch.pick(labels: ["New page title", "#8723 - eye: an agent's audit of a run"], expected: right, candidates: [("#8723 - eye: an agent's audit of a run", right)]),
    0,
    "a label Rex hasn't applied yet still accepts the one before it"
  )
  expect(PaneMatch.carries("#8723 - eye: an agent's audit of a run", labels: page), true, "a matched text area stays this pane's while its group carries the label")
  expect(PaneMatch.carries("Claude Code ~/rg/develop", labels: page), false, "and is dropped the moment Rex hands it to another pane")
  expect(PaneMatch.carries("anything", labels: []), true, "without a label to compare, a match is kept")
}

func paneLabelTests() {
  let long = "#8723 - eye: an agent's audit of a run, and why the verdict was what it was, with "
  expect(PaneMatch.carries("#8723 - eye: an agent's audit of a run, and why the verdict was what it was, with", labels: [long]), true,
         "a label Rex trimmed of its trailing space still carries")
  expect(PaneMatch.carries("#8723 - eye: an agent's audit of a run", labels: [long]), true,
         "a label Rex shortened still carries")
  expect(PaneMatch.carries("zsh", labels: ["zsh ~/rg/develop"]), false,
         "a few shared letters aren't enough: another pane's short label doesn't carry")
  expect(PaneMatch.carries("develop", labels: ["#8723 - eye"]), false, "another pane's label doesn't carry")
}
