import Foundation

func tabActionsTests() {
  expect(TabActions.others(count: 4, keep: 1), [0, 2, 3], "Close Other Tabs closes every tab but the one clicked")
  expect(TabActions.others(count: 1, keep: 0), [], "with one tab there's nothing else to close")
  expect(TabActions.toTheRight(count: 4, of: 1), [2, 3], "Close Tabs to the Right closes the tabs after the one clicked")
  expect(TabActions.toTheRight(count: 4, of: 3), [], "the last tab has nothing to its right")
  expect(TabActions.duplicateIndex(of: 1), 2, "a duplicate opens right after its original")

  var closed = ClosedTabs()
  expect(closed.pop() == nil, true, "Reopen Closed Tab has nothing to reopen at first")
  closed.push(url: "https://a.test/", index: 2)
  closed.push(url: "", index: 0)
  closed.push(url: "https://b.test/", index: 0)
  expect(closed.pop().map { "\($0.url) \($0.index)" }, "https://b.test/ 0", "the tab closed last reopens first, where it was")
  expect(closed.pop().map { "\($0.url) \($0.index)" }, "https://a.test/ 2", "a blank tab isn't kept to reopen")
  expect(closed.pop() == nil, true, "and then the stack is empty")

  for i in 0..<(ClosedTabs.limit + 5) { closed.push(url: "https://\(i).test/", index: 0) }
  var kept = 0
  while closed.pop() != nil { kept += 1 }
  expect(kept, ClosedTabs.limit, "only the last \(ClosedTabs.limit) closed tabs are kept")

  expect(TabActions.reopenIndex(saved: 5, count: 2), 2, "a reopened tab goes back to its old place, or the end if that's gone")
}
