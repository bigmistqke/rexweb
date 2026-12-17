import Foundation

func rexEventTests() {
  func line(_ event: [String: Any]) -> Data {
    try! JSONSerialization.data(withJSONObject: ["type": "session_event", "payload": ["session_id": "session:a", "event": event]])
  }
  func block(_ name: String) -> Data {
    line(["type": "block_event", "payload": ["block_id": "block:x", "name": name, "payload": [:]]])
  }

  expect(RexEvent.changesLayout(line(["type": "session_view_changed", "payload": ["revision": 3]])), true, "a view change moves panes")
  expect(RexEvent.changesLayout(line(["type": "block_created", "payload": [:]])), true, "a new block moves panes")
  expect(RexEvent.changesLayout(line(["type": "block_closed", "payload": [:]])), true, "a closed block moves panes")
  expect(RexEvent.changesLayout(line(["type": "active_window_changed", "payload": [:]])), true, "switching Rex tabs shows other panes")
  expect(RexEvent.changesLayout(block("size_changed")), true, "a block that changes size moves its pane")

  expect(RexEvent.changesLayout(line(["type": "client_connected", "payload": [:]])), false,
         "a client connecting doesn't move panes; RexWeb's own rex calls connect, so refreshing on it loops")
  expect(RexEvent.changesLayout(line(["type": "client_disconnected", "payload": [:]])), false, "nor does one disconnecting")
  expect(RexEvent.changesLayout(block("program_status_changed")), false, "an agent's status report doesn't move panes")
  expect(RexEvent.changesLayout(Data("not json".utf8)), false, "an unreadable line changes nothing")
}
