import Foundation

/// When a browser pane hides while Rex rearranges its window.
enum PaneLayout {
  /// What a pane's placement depends on apart from its rect. Rex animates a change to it (a split, a close, a zoom), so the pane hides until it settles;
  /// a rect-only change is a drag-resize, which the pane follows live.
  static func shape(of window: [String: Any], floating: Bool, rexWindow: Int, insets: String) -> String {
    let blocks = (window["layers"] as? [[String: Any]] ?? [])
      .flatMap { ($0["blocks"] as? [[String: Any]]) ?? [] }
      .compactMap { $0["block_id"] as? String }
      .sorted()
    let zoomed = window["zoomed_block_id"] as? String ?? ""
    return "\(blocks) \(zoomed) \(floating) \(rexWindow) \(insets)"
  }
}
