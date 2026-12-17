import Foundation

/// A browser pane as link routing sees it.
struct LinkPane {
  let id: String
  let session: String
  let lastActive: Date
}

/// Where a link clicked in Rex goes: always the clicked session, never another one.
enum LinkRoute {
  /// The block that has focus in the session's active window.
  static func focusedBlock(in view: [String: Any]) -> String? {
    guard let active = view["active_window_id"] as? String,
          let w = (view["windows"] as? [[String: Any]])?.first(where: { $0["window_id"] as? String == active }) else { return nil }
    return w["focused_block_id"] as? String
  }

  /// The session named by Rex's `Workspace.lastFocusedSession` preference, JSON data with a `sessionID`.
  static func session(fromPreference value: Any?) -> String? {
    guard let data = value as? Data,
          let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    return o["sessionID"] as? String
  }

  /// The session's most recently used browser pane.
  static func pane(in session: String, of panes: [LinkPane]) -> String? {
    panes.filter { $0.session == session }.max { $0.lastActive < $1.lastActive }?.id
  }

  /// `rex` arguments that place a new browser pane: right of the session's focused block, or in a new Rex tab when `linkTarget` is "tab".
  static func newPaneArgs(session: String, view: [String: Any]?, linkTarget: String) -> [String] {
    if linkTarget == "tab" { return ["run", "-s", session] }
    var args = ["split", "-s", session]
    if let view, let block = focusedBlock(in: view) { args += ["-b", block] }
    return args + ["--split=right"]
  }
}
