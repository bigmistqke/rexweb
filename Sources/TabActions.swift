/// Which tabs the tab menu's actions touch, by index in the pane's strip.
enum TabActions {
  static func others(count: Int, keep: Int) -> [Int] {
    (0..<count).filter { $0 != keep }
  }

  static func toTheRight(count: Int, of index: Int) -> [Int] {
    Array((index + 1)..<max(index + 1, count))
  }

  static func duplicateIndex(of index: Int) -> Int { index + 1 }

  static func reopenIndex(saved: Int, count: Int) -> Int { min(saved, count) }
}

/// A pane's recently closed tabs, for Reopen Closed Tab: the last closed comes back first.
struct ClosedTabs {
  /// How many closed tabs a pane remembers; older ones are dropped.
  static let limit = 20

  private var entries: [(url: String, index: Int)] = []

  /// Remembers a closed tab; a blank one has nothing to reopen.
  mutating func push(url: String, index: Int) {
    guard !url.isEmpty else { return }
    entries.append((url, index))
    if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
  }

  mutating func pop() -> (url: String, index: Int)? { entries.popLast() }

  var isEmpty: Bool { entries.isEmpty }
}
