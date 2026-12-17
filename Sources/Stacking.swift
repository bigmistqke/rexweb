import Foundation

/// Which app is frontmost, as stacking sees it.
enum FrontApp {
  case rex, rexWeb, other
}

/// How a pane's window stacks against its Rex window.
enum Stacking {
  /// Whether the pane floats above normal windows: only over the frontmost Rex window, and only while Rex or RexWeb is active.
  /// A click in Rex raises Rex's window, and a pane at the normal level would be covered until the next tick reorders it.
  static func floats(rexWindow: Int, rexWindows: [Int], order: [Int], frontApp: FrontApp) -> Bool {
    guard frontApp != .other else { return false }
    let front = order.first { rexWindows.contains($0) }
    return front == rexWindow
  }
}
