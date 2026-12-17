import AppKit
import ApplicationServices

/// Live pane bodies from Rex's Accessibility tree. They follow a drag-resize at screen rate, while Rex's layout reports come about once a second.
/// Rex's layout decides which panes exist; with Accessibility allowed, this decides where each one shows, and whether it shows at all.
final class AXPanes {
  static let askedFile = Config.dir.appendingPathComponent("accessibility-asked")

  /// What Accessibility says about a pane's body.
  enum Body {
    /// Where the pane shows now, in screen coordinates with a top-left origin.
    case live(CGRect)
    /// No text area in Rex's windows shows the pane: another tab or pane is in front.
    case notShown
    /// Accessibility isn't allowed; Rex's layout is all there is.
    case unknown
  }

  /// How long a pane goes without a text area carrying its label before a match by position alone is accepted.
  /// Covers a label Rex never shows; until then the pane stays hidden rather than show over another pane.
  static let labelGrace: TimeInterval = 1

  private var areas: [String: (text: AXUIElement, group: AXUIElement, shape: String)] = [:]
  private var lastSearch: [String: Date] = [:]
  private var lostSince: [String: Date] = [:]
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

  /// Pane `id`'s body. `labels` are the labels RexWeb gave its Rex pane, newest first; `shape` is its PaneLayout.shape.
  func body(of id: String, labels: [String], expected: CGRect, shape: String) -> Body {
    guard trusted else { return .unknown }
    if let a = areas[id], a.shape == shape,
       PaneMatch.carries(Self.attr(a.group, kAXDescriptionAttribute) ?? "", labels: labels),
       let f = Self.frame(a.text) {
      return .live(f)
    }
    areas[id] = nil
    if let t = lastSearch[id], Date().timeIntervalSince(t) < 0.15 { return .notShown }
    lastSearch[id] = Date()
    guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.superlogical.rex").first?.processIdentifier else { return .unknown }
    let found = Self.textAreas(pid: pid)
    let candidates = found.map { (description: $0.description, frame: $0.frame) }
    var pick = PaneMatch.pick(labels: labels, expected: expected, candidates: candidates)
    if pick == nil {
      let since = lostSince[id] ?? Date()
      lostSince[id] = since
      if Date().timeIntervalSince(since) >= Self.labelGrace {
        pick = PaneMatch.pick(labels: [], expected: expected, candidates: candidates)
      }
    }
    guard let i = pick else { return .notShown }
    lostSince[id] = nil
    areas[id] = (found[i].text, found[i].group, shape)
    return .live(found[i].frame)
  }

  func forget(_ id: String) {
    areas[id] = nil
    lastSearch[id] = nil
    lostSince[id] = nil
  }

  /// Every pane's terminal text area in Rex's windows, with its pane group and that group's description, the pane's label.
  /// Each pane, a browser pane included, is a terminal block.
  static func textAreas(pid: pid_t) -> [(text: AXUIElement, group: AXUIElement, description: String, frame: CGRect)] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.05)
    var found: [(AXUIElement, AXUIElement, String, CGRect)] = []
    func walk(_ e: AXUIElement, parent: AXUIElement, _ depth: Int) {
      if attr(e, kAXRoleAttribute) as String? == kAXTextAreaRole {
        if let f = frame(e) { found.append((e, parent, attr(parent, kAXDescriptionAttribute) ?? "", f)) }
        return
      }
      guard depth < 12, let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) else { return }
      kids.forEach { walk($0, parent: e, depth + 1) }
    }
    for w: AXUIElement in attr(app, kAXWindowsAttribute) ?? [] { walk(w, parent: w, 0) }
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
