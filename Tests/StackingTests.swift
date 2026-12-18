import Foundation

func stackingTests() {
  // Window numbers front to back: 7 is a Rex popover, 5 the front Rex window, 3 another app's, 2 a Rex window behind it.
  let order = [7, 5, 3, 2]
  let rexWindows = [5, 2]

  expect(
    Stacking.floats(rexWindow: 5, rexWindows: rexWindows, order: order, frontApp: .rex),
    true,
    "a pane over the front Rex window floats while Rex is active, so a click in Rex can't raise Rex's window over it"
  )
  expect(
    Stacking.floats(rexWindow: 5, rexWindows: rexWindows, order: order, frontApp: .rexWeb),
    true,
    "it keeps floating while RexWeb itself has the keyboard"
  )
  expect(
    Stacking.floats(rexWindow: 5, rexWindows: rexWindows, order: order, frontApp: .other),
    false,
    "it drops to normal while another app is active, so that app's windows cover it"
  )
  expect(
    Stacking.floats(rexWindow: 2, rexWindows: rexWindows, order: order, frontApp: .rex),
    false,
    "a pane over a Rex window that isn't the front one never floats, or it would cover the front window"
  )
  expect(
    Stacking.floats(rexWindow: 9, rexWindows: rexWindows, order: order, frontApp: .rex),
    false,
    "a Rex window that's no longer on screen doesn't float its pane"
  )
  expect(
    Stacking.floats(rexWindow: 5, rexWindows: rexWindows, order: [8, 5, 2], frontApp: .rex, covering: [8]),
    false,
    "another app's window over the pane, such as a menu bar popover that doesn't activate its app, keeps it at the normal level"
  )
  expect(
    Stacking.floats(rexWindow: 5, rexWindows: rexWindows, order: [7, 5, 3, 2], frontApp: .rex, covering: [2]),
    true,
    "a window behind the Rex window doesn't stop the pane floating"
  )
}
