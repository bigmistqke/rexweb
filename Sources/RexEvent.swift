import Foundation

/// Lines of `rex events -s SESSION --json`, as the Tracker reads them.
enum RexEvent {
  static let layoutEvents: Set<String> = [
    "session_view_changed", "block_created", "block_closed",
    "window_created", "window_closed", "active_window_changed",
  ]

  /// Whether the line can move a browser pane. Client connects and disconnects don't, and every `rex` call RexWeb makes causes one.
  static func changesLayout(_ line: Data) -> Bool {
    guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          let event = (o["payload"] as? [String: Any])?["event"] as? [String: Any],
          let type = event["type"] as? String else { return false }
    if type == "block_event" {
      return (event["payload"] as? [String: Any])?["name"] as? String == "size_changed"
    }
    return layoutEvents.contains(type)
  }
}
