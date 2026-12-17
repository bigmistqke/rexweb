import CoreGraphics
import Foundation

func paneLayoutTests() {
  let window: [String: Any] = [
    "window_id": "window:1",
    "layers": [["kind": "tiled", "blocks": [["block_id": "block:term"], ["block_id": "block:web"]]]],
  ]
  let split: [String: Any] = [
    "window_id": "window:1",
    "layers": [["kind": "tiled", "blocks": [["block_id": "block:term"], ["block_id": "block:web"], ["block_id": "block:new"]]]],
  ]
  let zoomed = window.merging(["zoomed_block_id": "block:web"]) { $1 }

  let before = PaneLayout.shape(of: window, floating: false, rexWindow: 4, insets: "i")
  expect(
    PaneLayout.shape(of: window, floating: false, rexWindow: 4, insets: "i"),
    before,
    "the same window gives the same shape, whatever the pane's rect, so a drag-resize follows live"
  )
  expect(
    PaneLayout.shape(of: split, floating: false, rexWindow: 4, insets: "i") == before,
    false,
    "a pane added to the window changes the shape, so the pane hides while Rex animates the split"
  )
  expect(
    PaneLayout.shape(of: zoomed, floating: false, rexWindow: 4, insets: "i") == before,
    false,
    "zooming a pane changes the shape"
  )
  expect(
    PaneLayout.shape(of: window, floating: true, rexWindow: 4, insets: "i") == before,
    false,
    "a pane that starts floating changes the shape"
  )
  expect(
    PaneLayout.shape(of: window, floating: false, rexWindow: 6, insets: "i") == before,
    false,
    "a pane that moves to another Rex window changes the shape"
  )
  expect(
    PaneLayout.shape(of: window, floating: false, rexWindow: 4, insets: "j") == before,
    false,
    "a change to Rex's pane chrome changes the shape"
  )
}
