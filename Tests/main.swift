import Foundation

var failures = 0

func expect<T: Equatable>(_ actual: T, _ wanted: T, _ name: String) {
  if actual == wanted {
    print("ok   \(name)")
  } else {
    failures += 1
    print("FAIL \(name)\n     got:    \(actual)\n     wanted: \(wanted)")
  }
}

let earlier = Date(timeIntervalSince1970: 100)
let later = Date(timeIntervalSince1970: 200)

let view: [String: Any] = [
  "active_window_id": "window:2",
  "windows": [
    ["window_id": "window:1", "focused_block_id": "block:other-tab"],
    ["window_id": "window:2", "focused_block_id": "block:claude"],
  ],
]

expect(LinkRoute.focusedBlock(in: view), "block:claude", "the focused block is the one in the active window")
expect(LinkRoute.focusedBlock(in: ["windows": []]), nil, "a view without an active window has no focused block")

let preference = try! JSONSerialization.data(withJSONObject: ["sessionID": "session:a"])
expect(LinkRoute.session(fromPreference: preference), "session:a", "Rex's lastFocusedSession preference names the session")
expect(LinkRoute.session(fromPreference: nil), nil, "no preference, no session")
expect(LinkRoute.session(fromPreference: Data("not json".utf8)), nil, "an unreadable preference names no session")

let panes = [
  LinkPane(id: "block:a1", session: "session:a", lastActive: earlier),
  LinkPane(id: "block:a2", session: "session:a", lastActive: later),
  LinkPane(id: "block:b1", session: "session:b", lastActive: later.addingTimeInterval(50)),
]

expect(LinkRoute.pane(in: "session:a", of: panes), "block:a2", "the session's most recently used browser pane takes the tab")
expect(LinkRoute.pane(in: "session:c", of: panes), nil, "a session without a browser pane gets none, not another session's pane")

expect(
  LinkRoute.newPaneArgs(session: "session:a", view: view, linkTarget: "split"),
  ["split", "-s", "session:a", "-b", "block:claude", "--split=right"],
  "a new pane splits to the right of the clicked block, in the clicked session"
)
expect(
  LinkRoute.newPaneArgs(session: "session:a", view: nil, linkTarget: "split"),
  ["split", "-s", "session:a", "--split=right"],
  "without the session's view, the split still names the session"
)
expect(
  LinkRoute.newPaneArgs(session: "session:a", view: view, linkTarget: "tab"),
  ["run", "-s", "session:a"],
  "with links set to tab, a new pane opens in a new Rex tab of the session"
)

if failures > 0 {
  print("\(failures) failed")
  exit(1)
}
print("all passed")
