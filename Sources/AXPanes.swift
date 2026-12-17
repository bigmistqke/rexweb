import AppKit
import ApplicationServices

/// Live pane bodies from Rex's Accessibility tree. They follow a drag-resize at screen rate, while Rex's layout reports come about once a second.
/// Rex's layout still decides which panes exist and where they belong; this only sharpens the frame of a pane already placed.
final class AXPanes {
  static let askedFile = Config.dir.appendingPathComponent("accessibility-asked")

  private var areas: [String: (element: AXUIElement, shape: String)] = [:]
  private var lastSearch: [String: Date] = [:]
  private var trusted = AXIsProcessTrusted()
  private var reported = false

  /// Asks for Accessibility once ever, then rechecks every 2 s so a later grant takes effect without a restart.
  func start() {
    if !trusted && !FileManager.default.fileExists(atPath: Self.askedFile.path) {
      try? FileManager.default.createDirectory(at: Config.dir, withIntermediateDirectories: true)
      try? Data().write(to: Self.askedFile)
      _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    recheck()
    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.recheck() }
  }

  private func recheck() {
    trusted = AXIsProcessTrusted()
    if trusted {
      reported = false
    } else if !reported {
      reported = true
      areas = [:]
      Links.record("accessibility: not allowed, so panes follow a drag-resize only as often as Rex reports its layout, about once a second. Allow RexWeb in System Settings > Privacy & Security > Accessibility")
    }
  }

  /// Pane `id`'s live body in screen coordinates with a top-left origin, or nil to keep Rex's layout.
  /// `shape` is the pane's PaneLayout.shape; a new shape matches the pane again.
  func body(of id: String, expected: CGRect, shape: String) -> CGRect? {
    guard trusted else { return nil }
    if let a = areas[id], a.shape == shape, let f = Self.frame(a.element) { return f }
    areas[id] = nil
    if let t = lastSearch[id], Date().timeIntervalSince(t) < 0.5 { return nil }
    lastSearch[id] = Date()
    guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.superlogical.rex").first?.processIdentifier else { return nil }
    let found = Self.textAreas(pid: pid)
    guard let i = PaneMatch.match(expected: [id: expected], candidates: found.map(\.frame))[id] else { return nil }
    areas[id] = (found[i].element, shape)
    return found[i].frame
  }

  func forget(_ id: String) {
    areas[id] = nil
    lastSearch[id] = nil
  }

  /// Every pane's terminal text area in Rex's windows. Each pane, a browser pane included, is a terminal block.
  static func textAreas(pid: pid_t) -> [(element: AXUIElement, frame: CGRect)] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.05)
    var found: [(AXUIElement, CGRect)] = []
    func walk(_ e: AXUIElement, _ depth: Int) {
      if attr(e, kAXRoleAttribute) as String? == kAXTextAreaRole {
        if let f = frame(e) { found.append((e, f)) }
        return
      }
      guard depth < 12, let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) else { return }
      kids.forEach { walk($0, depth + 1) }
    }
    for w: AXUIElement in attr(app, kAXWindowsAttribute) ?? [] { walk(w, 0) }
    return found
  }

  static func attr<T>(_ e: AXUIElement, _ name: String) -> T? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
    return v as? T
  }

  static func frame(_ e: AXUIElement) -> CGRect? {
    guard let p: AXValue = attr(e, kAXPositionAttribute), let s: AXValue = attr(e, kAXSizeAttribute) else { return nil }
    var origin = CGPoint.zero, size = CGSize.zero
    guard AXValueGetValue(p, .cgPoint, &origin), AXValueGetValue(s, .cgSize, &size), size.width > 0, size.height > 0 else { return nil }
    return CGRect(origin: origin, size: size)
  }
}
