import AppKit
import CommonCrypto
import SQLite3
import CoreGraphics
import Network
import Security
import WebKit

struct Config {
  var top: Double?, left: Double?, right: Double?, bottom: Double?
  var gap: Double?, header: Double?, radius: Double?
  var port = 18802
  var searchURL = "https://www.google.com/search?q=%s"
  var fallbackBrowser = ""
  var linkTarget = "split"
  var openMode = "pane"
  var rexBin = ""
  var configError: String?

  static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".rexweb")

  static func findRex() -> String {
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser.path
    var candidates: [String] = []
    for root in ["/Applications", "\(home)/Applications"] {
      for app in ["Rex", "Rex Beta"] {
        candidates.append("\(root)/\(app).app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex")
      }
    }
    candidates += ["/opt/homebrew/bin/rex", "/usr/local/bin/rex", "\(home)/.local/bin/rex"]
    return candidates.first { fm.isExecutableFile(atPath: $0) } ?? "rex"
  }

  static func load() -> Config {
    var c = Config()
    defer {
      if let bin = ProcessInfo.processInfo.environment["REX_BIN"], !bin.isEmpty { c.rexBin = bin }
      if c.rexBin.isEmpty { c.rexBin = findRex() }
    }
    let url = dir.appendingPathComponent("config.json")
    guard let data = try? Data(contentsOf: url) else { return c }
    guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      c.configError = "~/.rexweb/config.json isn't a valid JSON object"
      return c
    }
    func n(_ k: String) -> Double? { (o[k] as? NSNumber)?.doubleValue }
    c.top = n("top"); c.left = n("left"); c.right = n("right"); c.bottom = n("bottom")
    c.gap = n("gap"); c.header = n("header"); c.radius = n("radius")
    if let p = o["port"] as? NSNumber { c.port = p.intValue }
    if let b = o["rex_bin"] as? String { c.rexBin = b }
    if let u = o["search_url"] as? String {
      if u.contains("%s") { c.searchURL = u } else { c.configError = "search_url needs %s where the query goes" }
    }
    if let f = o["fallback_browser"] as? String { c.fallbackBrowser = f }
    if let m = o["open"] as? String {
      if ["pane", "tab"].contains(m) { c.openMode = m } else { c.configError = "open must be \"pane\" or \"tab\"" }
    }
    if let t = o["links"] as? String {
      if ["tab", "split"].contains(t) { c.linkTarget = t } else { c.configError = "links must be \"split\" or \"tab\"" }
    }
    return c
  }
}

var config = Config.load()

enum Auth {
  static let file = Config.dir.appendingPathComponent("token")

  static let token: String = {
    let fm = FileManager.default
    try? fm.createDirectory(at: Config.dir, withIntermediateDirectories: true)
    if let t = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), t.count >= 32 {
      try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
      return t
    }
    var bytes = [UInt8](repeating: 0, count: 32)
    _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    let t = bytes.map { String(format: "%02x", $0) }.joined()
    fm.createFile(atPath: file.path, contents: Data(t.utf8), attributes: [.posixPermissions: 0o600])
    return t
  }()

  static func matches(_ given: String?) -> Bool {
    guard let given else { return false }
    let a = Array(given.utf8), b = Array(token.utf8)
    guard a.count == b.count else { return false }
    return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
  }
}

struct Insets: Equatable {
  var top, left, right, bottom, gap, header, radius: Double
  var floatHeader = 36.0
  var floatTop = 38.0, floatLeft = 0.0, floatRight = 0.0
}

enum RexChrome {
  static let domain = "com.superlogical.rex" as CFString

  static func value(_ key: String) -> Any? {
    CFPreferencesCopyAppValue("Workspace.\(key)" as CFString, domain)
  }

  static func read() -> Insets {
    CFPreferencesAppSynchronize(domain)
    let compact = value("paneDensity") as? String == "compact"
    let e = compact ? 0.0 : 8.0
    var i = compact
      ? Insets(top: 41, left: e, right: e, bottom: e, gap: 2, header: 35, radius: 0)
      : Insets(top: 46, left: e, right: e, bottom: e, gap: 8, header: 36, radius: 10)
    let headers = value("paneHeaderVisibility") as? String
      ?? (((value("showsPaneHeaders") as? NSNumber)?.boolValue ?? true) ? "always" : "never")
    if headers != "always" { i.header = 0; i.floatHeader = 0 }
    let toolbar = value("toolbarBehavior") as? String ?? "alwaysShow"
    i.floatTop = i.top - e
    if value("tabStyle") as? String != "vertical", toolbar != "alwaysShow" { i.top = e; i.floatTop = 0 }
    if value("tabStyle") as? String == "vertical" {
      i.top = e
      i.floatTop = 38
      let collapsed = (value("sidebarCollapsed") as? NSNumber)?.boolValue ?? false
      if !collapsed {
        let w = (value("sidebarWidth") as? NSNumber)?.doubleValue ?? 0
        if value("sidebarPosition") as? String == "right" { i.right = w; i.floatRight = w } else { i.left = w; i.floatLeft = w; i.floatTop = 0 }
      }
    }
    if let t = config.top { i.top = t }
    if let l = config.left { i.left = l }
    if let r = config.right { i.right = r }
    if let b = config.bottom { i.bottom = b }
    if let g = config.gap { i.gap = g }
    if let h = config.header { i.header = h }
    if let r = config.radius { i.radius = r }
    return i
  }
}

func orNull(_ v: Any?) -> Any { v ?? NSNull() }

func log(_ s: String) {
  FileHandle.standardError.write(("[rexweb] " + s + "\n").data(using: .utf8)!)
}

enum Rex {
  static let queue = DispatchQueue(label: "rexweb.rex", attributes: .concurrent)

  @discardableResult
  static func run(_ args: [String]) -> Data? {
    call(args).output
  }

  /// Runs rex; `output` is nil when it fails, and `error` holds what it printed on stderr.
  static func call(_ args: [String]) -> (output: Data?, error: String) {
    let p = Process()
    if config.rexBin.contains("/") {
      p.executableURL = URL(fileURLWithPath: config.rexBin)
      p.arguments = args
    } else {
      p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
      p.arguments = [config.rexBin] + args
    }
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    do { try p.run() } catch { log("rex failed: \(error)"); return (nil, "\(error)") }
    var errData = Data()
    let errDone = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); errDone.signal() }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    errDone.wait()
    p.waitUntilExit()
    let message = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return (p.terminationStatus == 0 ? data : nil, message)
  }

  static func view(_ session: String) -> [String: Any]? {
    let args = String(data: try! JSONSerialization.data(withJSONObject: ["session_id": session]), encoding: .utf8)!
    guard let data = run(["api", "call", "session.view", args]) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
  }

  static func async(_ args: [String]) { queue.async { run(args) } }

  static var version: String?
  static func checkVersion() {
    queue.async {
      let v = run(["version"]).map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
      DispatchQueue.main.async { version = v }
      if v == nil { log("can't run rex at \(config.rexBin); set rex_bin in ~/.rexweb/config.json") }
    }
  }

  struct Grid { let columns, rows, cellWidth, cellHeight: Double }

  static func size(block: String, session: String) -> (displayed: Bool, grid: Grid?)? {
    guard let data = run(["block", "call", "-s", session, "-b", block, "size"]),
          let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    let shown = !((o["desired"] as? [Any]) ?? []).isEmpty
    func n(_ k: String) -> Double? { (o[k] as? NSNumber)?.doubleValue }
    guard let c = n("columns"), let r = n("rows"), let w = n("cell_width_px"), let h = n("cell_height_px") else { return (shown, nil) }
    return (shown, Grid(columns: c, rows: r, cellWidth: w, cellHeight: h))
  }

  static let labelQueue = DispatchQueue(label: "rexweb.label")
  static var pendingLabels: [String: (String, String)] = [:]
  static let labelLock = NSLock()

  static func setLabel(block: String, session: String, _ label: String) {
    labelLock.lock(); pendingLabels[block] = (session, label); labelLock.unlock()
    labelQueue.async {
      labelLock.lock(); let next = pendingLabels.removeValue(forKey: block); labelLock.unlock()
      guard let (session, label) = next else { return }
      run(["block", "rename", "-s", session, block, label])
    }
  }
}

final class OverlayWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

/// One browser pane: the overlay window over a Rex pane, its bar, and its tabs.
/// `id` is the Rex block ID; each tab's ID is `<block>.<n>`.
final class Panel: NSObject, NSTextFieldDelegate {
  let id: String
  let session: String
  let window: OverlayWindow
  let strip = TabStrip()
  let bar = NSView()
  let content = NSView()
  let urlField = NSTextField()
  let backButton = NSButton()
  let forwardButton = NSButton()
  let reloadButton = NSButton()
  var tabs: [Tab] = []
  private(set) var active: Tab!
  var nextTab = 1
  var closed = ClosedTabs()
  var lastLabel = ""
  /// The labels last given to the Rex pane, newest first; Rex may still show the older one.
  var rexLabels: [String] = []
  var visible = false
  var lastFrame = NSRect.zero
  var layoutKey = ""
  var settleUntil = Date.distantPast
  var lastActive = Date()
  var focusedInRex = false
  var pendingFocus = false
  var focusURLWhenShown = false
  var cutouts: [CGRect] = []
  var cutoutSize = CGSize.zero

  static let barHeight: CGFloat = 30
  static let stripHeight: CGFloat = 28
  static let store = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "6F1C0D2A-9C3B-4E55-9B7A-5E3B0AEB0001")!)

  init(id: String, session: String) {
    self.id = id
    self.session = session
    window = OverlayWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                           styleMask: [.borderless], backing: .buffered, defer: false)
    super.init()

    window.isReleasedWhenClosed = false
    window.hasShadow = false
    window.backgroundColor = .clear
    window.isOpaque = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

    let root = NSView()
    root.wantsLayer = true
    root.layer?.cornerRadius = 10
    root.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    root.layer?.masksToBounds = true
    root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    window.contentView = root

    for (b, sym, tip, sel) in [(backButton, "chevron.left", "Back", #selector(goBack)),
                               (forwardButton, "chevron.right", "Forward", #selector(goForward)),
                               (reloadButton, "arrow.clockwise", "Reload", #selector(reload))] {
      b.image = NSImage(systemSymbolName: sym, accessibilityDescription: tip)
      b.bezelStyle = .accessoryBarAction
      b.isBordered = false
      b.toolTip = tip
      b.target = self
      b.action = sel
      bar.addSubview(b)
    }
    urlField.placeholderString = "Search or enter address"
    urlField.font = .systemFont(ofSize: 12)
    urlField.bezelStyle = .roundedBezel
    urlField.focusRingType = .none
    urlField.lineBreakMode = .byTruncatingTail
    urlField.usesSingleLineMode = true
    urlField.delegate = self
    urlField.target = self
    urlField.action = #selector(submitURL)
    bar.addSubview(urlField)

    strip.panel = self
    root.addSubview(strip)
    root.addSubview(bar)
    root.addSubview(content)
    NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
      self?.layout()
    }
    NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
      guard let self else { return }
      self.lastActive = Date()
      self.active?.lastActive = Date()
      Rex.async(["focus", "-s", self.session, self.id])
    }
  }

  /// Adds a tab after the active one; `select` brings it to the front.
  /// `number` restores a saved tab under its old ID; a new tab takes the next free one.
  /// `at` places it in the strip; by default it goes right after the tab in front.
  @discardableResult
  func addTab(_ url: String, select: Bool, number: Int? = nil, at index: Int? = nil) -> Tab {
    let n = number ?? nextTab
    nextTab = max(nextTab, n + 1)
    let t = Tab(id: "\(id).\(n)", panel: self)
    lastActive = Date()
    let at = index ?? active.flatMap { a in tabs.firstIndex { $0 === a } }.map { $0 + 1 } ?? tabs.count
    tabs.insert(t, at: max(0, min(at, tabs.count)))
    content.addSubview(t.web, positioned: .below, relativeTo: active?.web)
    if !url.isEmpty { t.load(url) }
    if active == nil || select { self.select(t) } else { tabsChanged() }
    return t
  }

  func select(_ t: Tab) {
    guard tabs.contains(where: { $0 === t }) else { return }
    let hadFocus = window.isKeyWindow && active.map { window.firstResponder === $0.web } == true
    active = t
    t.lastActive = Date()
    content.addSubview(t.web, positioned: .above, relativeTo: nil)
    if hadFocus { window.makeFirstResponder(t.web) }
    tabsChanged()
  }

  /// Closes one tab; the last one closes the Rex pane, which closes the panel.
  func closeTab(_ t: Tab) {
    guard let i = tabs.firstIndex(where: { $0 === t }) else { return }
    if tabs.count == 1 { Rex.async(["block", "close", id]); return }
    closed.push(url: t.address, index: i)
    tabs.remove(at: i)
    if t === active { select(tabs[min(i, tabs.count - 1)]) }
    t.close()
    tabsChanged()
  }

  func reopenClosed() {
    guard let c = closed.pop() else { return }
    addTab(c.url, select: true, at: TabActions.reopenIndex(saved: c.index, count: tabs.count))
  }

  func duplicate(_ t: Tab) {
    guard let i = tabs.firstIndex(where: { $0 === t }) else { return }
    addTab(t.address, select: true, at: TabActions.duplicateIndex(of: i))
  }

  func closeOthers(_ t: Tab) {
    guard let i = tabs.firstIndex(where: { $0 === t }) else { return }
    TabActions.others(count: tabs.count, keep: i).map { tabs[$0] }.forEach(closeTab)
  }

  func closeToTheRight(_ t: Tab) {
    guard let i = tabs.firstIndex(where: { $0 === t }) else { return }
    TabActions.toTheRight(count: tabs.count, of: i).map { tabs[$0] }.forEach(closeTab)
  }

  /// Opens the tab's page in a new browser pane to the right of this one, and closes the tab here.
  func moveToNewPane(_ t: Tab) {
    guard tabs.count > 1 else { return }
    App.shared.openPane(beside: id, session: session, url: t.address)
    closeTab(t)
  }

  /// Restarts a tab hard: a new web view, with a web content process of its own, at the page the
  /// old one showed, for a page that hangs or a process that went bad. The old view and its
  /// process go. The tab keeps its ID and its place among the tabs.
  @discardableResult
  func restart(_ t: Tab) -> Tab {
    guard let i = tabs.firstIndex(where: { $0 === t }) else { return t }
    let url = t.address
    let fresh = Tab(id: t.id, panel: self)
    tabs[i] = fresh
    content.addSubview(fresh.web, positioned: .below, relativeTo: t.web)
    if !url.isEmpty { fresh.load(url) }
    if t === active { select(fresh) }
    t.close()
    tabsChanged()
    return fresh
  }

  func move(_ t: Tab, to index: Int) {
    guard let i = tabs.firstIndex(where: { $0 === t }) else { return }
    tabs.remove(at: i)
    tabs.insert(t, at: max(0, min(index, tabs.count)))
    tabsChanged()
  }

  func cycle(_ step: Int) {
    guard let i = tabs.firstIndex(where: { $0 === active }) else { return }
    select(tabs[(i + step + tabs.count) % tabs.count])
  }

  func tabsChanged() {
    layout()
    strip.reload()
    updateChrome()
    TabStore.save(self)
  }

  /// Makes the parts of the panel under `holes` transparent, so the Rex windows there show
  /// through and take the clicks. Both are in screen coordinates with the origin at top left.
  func cutOut(_ holes: [CGRect], frame: CGRect) {
    let local = holes.map { $0.intersection(frame) }.filter { !$0.isEmpty }
      .map { CGRect(x: $0.minX - frame.minX, y: frame.maxY - $0.maxY, width: $0.width, height: $0.height) }
    guard local != cutouts || frame.size != cutoutSize, let layer = window.contentView?.layer else { return }
    cutouts = local
    cutoutSize = frame.size
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if local.isEmpty {
      layer.mask = nil
    } else {
      let path = CGMutablePath()
      path.addRect(CGRect(origin: .zero, size: frame.size))
      local.forEach { path.addRect($0) }
      let mask = CAShapeLayer()
      mask.frame = CGRect(origin: .zero, size: frame.size)
      mask.path = path
      mask.fillRule = .evenOdd
      layer.mask = mask
    }
    CATransaction.commit()
  }

  func layout() {
    guard let root = window.contentView else { return }
    let b = root.bounds
    let s = Panel.stripHeight
    let h = Panel.barHeight
    strip.frame = NSRect(x: 0, y: b.height - s, width: b.width, height: s)
    bar.frame = NSRect(x: 0, y: b.height - s - h, width: b.width, height: h)
    backButton.frame = NSRect(x: 6, y: 4, width: 24, height: 22)
    forwardButton.frame = NSRect(x: 30, y: 4, width: 24, height: 22)
    reloadButton.frame = NSRect(x: 54, y: 4, width: 24, height: 22)
    urlField.frame = NSRect(x: 84, y: 4, width: max(40, b.width - 92), height: 22)
    content.frame = NSRect(x: 0, y: 0, width: b.width, height: max(0, b.height - s - h))
    for t in tabs { t.web.frame = content.bounds }
    strip.layoutTabs()
  }

  func updateChrome() {
    guard let web = active?.web else { return }
    backButton.isEnabled = web.canGoBack
    forwardButton.isEnabled = web.canGoForward
    if window.firstResponder != urlField.currentEditor() {
      urlField.stringValue = web.url?.absoluteString ?? ""
    }
    guard let title = active.label, !title.isEmpty else { return }
    let label = String(title.prefix(80))
    if label != lastLabel {
      lastLabel = label
      rexLabels = [label] + rexLabels.prefix(1)
      Rex.setLabel(block: id, session: session, label)
    }
  }

  @objc func goBack() { active.web.goBack() }
  @objc func goForward() { active.web.goForward() }
  @objc func reload() { active.web.reload() }
  @objc func submitURL() {
    active.load(urlField.stringValue)
    window.makeFirstResponder(active.web)
  }

  func focusURL() {
    window.makeFirstResponder(urlField)
    urlField.currentEditor()?.selectAll(nil)
  }

  func close() {
    tabs.forEach { $0.close() }
    tabs = []
    window.orderOut(nil)
    window.close()
  }
}

/// One page in a browser pane.
final class Tab: NSObject, WKNavigationDelegate, WKUIDelegate {
  let id: String
  unowned let panel: Panel
  let web: WKWebView
  var loadWaiters: [(String?) -> Void] = []
  var lastError: String?
  var requested: URL?

  /// The page's address, or the one it was asked to load while it hasn't one yet.
  var address: String { web.url?.absoluteString ?? requested?.absoluteString ?? "" }
  var lastActive = Date()
  var favicon: NSImage?
  var faviconURL: URL?
  var popups: [Popup] = []

  init(id: String, panel: Panel) {
    self.id = id
    self.panel = panel
    let conf = WKWebViewConfiguration()
    conf.websiteDataStore = Panel.store
    conf.applicationNameForUserAgent = "Version/26.4 Safari/605.1.15"
    conf.preferences.isElementFullscreenEnabled = true
    conf.allowsAirPlayForMediaPlayback = true
    web = WKWebView(frame: .zero, configuration: conf)
    super.init()
    web.navigationDelegate = self
    web.uiDelegate = self
    web.isInspectable = true
    web.allowsBackForwardNavigationGestures = true
    web.allowsMagnification = true
    for k in Tab.observed { web.addObserver(self, forKeyPath: k, options: .new, context: nil) }
  }

  static let observed = ["title", "URL", "canGoBack", "canGoForward", "isLoading"]

  var isActive: Bool { panel.active === self }
  /// The page's title, or its host while it has none.
  var label: String? { web.title?.isEmpty == false ? web.title : web.url?.host }

  override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
    if keyPath == "URL" { TabStore.save(panel) }
    if isActive { panel.updateChrome() }
    panel.strip.reload()
  }

  func info() -> [String: Any] {
    ["id": id, "pane": panel.id, "session": panel.session, "url": web.url?.absoluteString ?? "", "title": web.title ?? "",
     "loading": web.isLoading, "active": isActive, "visible": panel.visible && isActive, "error": orNull(lastError)]
  }

  static func normalize(_ raw: String) -> URL? {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return nil }
    if s.contains("://") || s.hasPrefix("about:") || s.hasPrefix("data:") { return URL(string: s) }
    if s.hasPrefix("localhost") || s.hasPrefix("127.") || s.hasPrefix("[::1]") || s.range(of: #"^\d+$"#, options: .regularExpression) != nil {
      let hostPort = s.range(of: #"^\d+$"#, options: .regularExpression) != nil ? "localhost:\(s)" : s
      return URL(string: "http://" + hostPort)
    }
    if !s.contains(" ") && s.contains(".") { return URL(string: "https://" + s) }
    let q = s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) ?? s
    return URL(string: config.searchURL.replacingOccurrences(of: "%s", with: q))
  }

  func load(_ raw: String, done: ((String?) -> Void)? = nil) {
    guard let url = Tab.normalize(raw) else { done?("bad url"); return }
    requested = url
    if let done { loadWaiters.append(done) }
    if url.isFileURL {
      web.loadFileURL(url, allowingReadAccessTo: LocalFile.readAccess(for: url))
    } else {
      web.load(URLRequest(url: url))
    }
  }

  var refusedError: String? {
    guard let req = requested, req.scheme != "about", web.url == nil || web.url?.absoluteString == "about:blank" else { return nil }
    return "WebKit didn't load \(req.absoluteString). Its port may be one WebKit blocks"
  }

  func waitForLoad(_ done: @escaping (String?) -> Void) {
    if !web.isLoading { done(lastError ?? refusedError); return }
    loadWaiters.append(done)
  }

  func finishWaiters(_ err: String?) {
    let w = loadWaiters
    loadWaiters = []
    w.forEach { $0(err) }
  }

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { lastError = nil }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    lastError = nil
    finishWaiters(nil)
    panel.updateChrome()
    loadFavicon()
  }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

  func failed(_ error: Error) {
    let e = error as NSError
    if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
    lastError = e.localizedDescription
    finishWaiters(lastError)
  }

  func loadFavicon() {
    let js = "(document.querySelector('link[rel~=\"icon\"]') || {}).href || (location.protocol.startsWith('http') ? location.origin + '/favicon.ico' : '')"
    web.evaluateJavaScript(js) { [weak self] v, _ in
      guard let self, let s = v as? String, let url = URL(string: s), url != self.faviconURL else { return }
      self.faviconURL = url
      Panel.store.httpCookieStore.getAllCookies { cookies in
        var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 10)
        HTTPCookie.requestHeaderFields(with: cookies.filter { CookieMatch.sends(domain: $0.domain, path: $0.path, secure: $0.isSecure, to: url) })
          .forEach { req.setValue($1, forHTTPHeaderField: $0) }
        URLSession.shared.dataTask(with: req) { data, _, _ in
          guard let data, let img = NSImage(data: data) else { return }
          DispatchQueue.main.async {
            guard self.faviconURL == url else { return }
            self.favicon = img
            self.panel.strip.reload()
          }
        }.resume()
      }
    }
  }

  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    let isPopup = windowFeatures.width != nil || windowFeatures.height != nil || navigationAction.navigationType == .other
    if !isPopup {
      if let url = navigationAction.request.url { panel.addTab(url.absoluteString, select: true) }
      return nil
    }
    let popup = Popup(configuration: configuration, features: windowFeatures, parent: panel.window)
    popup.onClose = { [weak self, weak popup] in self?.popups.removeAll { $0 === popup } }
    popups.append(popup)
    return popup.web
  }

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    let flags = navigationAction.modifierFlags
    if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url,
       flags.contains(.command) || navigationAction.buttonNumber == 2 {
      panel.addTab(url.absoluteString, select: flags.contains(.shift))
      decisionHandler(.cancel)
      return
    }
    decisionHandler(.allow)
  }

  func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
               initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
    let a = NSAlert(); a.messageText = message; a.beginSheetModal(for: panel.window) { _ in completionHandler() }
  }

  func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
               initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
    let a = NSAlert(); a.messageText = message; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
    a.beginSheetModal(for: panel.window) { completionHandler($0 == .alertFirstButtonReturn) }
  }

  func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
               initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
    let p = NSOpenPanel(); p.allowsMultipleSelection = parameters.allowsMultipleSelection
    p.canChooseDirectories = parameters.allowsDirectories
    p.beginSheetModal(for: panel.window) { completionHandler($0 == .OK ? p.urls : nil) }
  }

  func close() {
    popups.forEach { $0.window.close() }
    popups = []
    finishWaiters("closed")
    for k in Tab.observed { web.removeObserver(self, forKeyPath: k) }
    web.removeFromSuperview()
  }
}

/// The row of tabs above the bar, shown while a pane has more than one.
final class TabStrip: NSView {
  weak var panel: Panel? { didSet { plus.panel = panel } }
  var items: [TabItem] = []
  let plus = PlusButton()

  override init(frame: NSRect) {
    super.init(frame: frame)
    addSubview(plus)
  }

  required init?(coder: NSCoder) { fatalError() }

  var geometry: StripGeometry { StripGeometry(count: items.count, width: bounds.width, height: bounds.height) }

  override var isFlipped: Bool { true }

  override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.underPageBackgroundColor.setFill()
    bounds.fill()
  }

  func reload() {
    guard let panel else { return }
    let tabs = panel.tabs
    let kept = items.filter { v in tabs.contains { $0 === v.tab } }
    items.filter { v in !kept.contains(v) }.forEach { $0.removeFromSuperview() }
    items = tabs.map { t in
      if let v = kept.first(where: { $0.tab === t }) { return v }
      let v = TabItem(); v.tab = t; addSubview(v); return v
    }
    items.forEach { $0.needsDisplay = true }
    layoutTabs()
  }

  func layoutTabs() {
    let g = geometry
    for (v, r) in zip(items, g.tabs) where !v.dragging { v.frame = r }
    plus.frame = g.plus
    plus.glyph = g.plusGlyph.offsetBy(dx: -g.plus.minX, dy: -g.plus.minY)
    plus.needsDisplay = true
  }
}

/// The strip's [+]: opens a new tab, as Cmd-T does.
final class PlusButton: NSView {
  weak var panel: Panel?
  var hovering = false
  var area: NSTrackingArea?

  override var isFlipped: Bool { true }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area { removeTrackingArea(area) }
    area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
    addTrackingArea(area!)
  }

  override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
  override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
  override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

  /// The glyph's rect, set by the strip from StripGeometry.plusGlyph.
  var glyph = NSRect.zero

  override func draw(_ dirtyRect: NSRect) {
    guard let img = NSImage(systemSymbolName: "plus", accessibilityDescription: "New tab") else { return }
    let cfg = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
      .applying(.init(paletteColors: [hovering ? .labelColor : .secondaryLabelColor]))
    img.withSymbolConfiguration(cfg)?.draw(in: glyph)
  }

  override func mouseUp(with event: NSEvent) {
    guard let panel, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    panel.addTab("", select: true)
    panel.focusURL()
  }
}

final class TabItem: NSView {
  weak var tab: Tab?
  var hovering = false
  var dragging = false
  var dragStart: NSPoint?
  var originX: CGFloat = 0
  var area: NSTrackingArea?

  override var isFlipped: Bool { true }

  var closeGlyph: NSRect { StripGeometry.closeGlyph(inTabOf: bounds.size) }
  var closeRect: NSRect { closeGlyph.insetBy(dx: -2.5, dy: -2.5) }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area { removeTrackingArea(area) }
    area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
    addTrackingArea(area!)
  }

  override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
  override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
  override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

  override func draw(_ dirtyRect: NSRect) {
    guard let tab else { return }
    let on = tab.isActive
    if on || hovering {
      let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 0).offsetBy(dx: 0, dy: 0), xRadius: 6, yRadius: 6)
      (on ? NSColor.windowBackgroundColor : NSColor.windowBackgroundColor.withAlphaComponent(0.5)).setFill()
      path.fill()
      NSRect(x: 0, y: bounds.height - 6, width: bounds.width, height: 6).fill()
    }
    var x: CGFloat = 8
    let iconRect = NSRect(x: x, y: (bounds.height - 14) / 2, width: 14, height: 14)
    if tab.web.isLoading {
      let p = NSBezierPath()
      p.appendArc(withCenter: NSPoint(x: iconRect.midX, y: iconRect.midY), radius: 5.5,
                  startAngle: CGFloat(Date().timeIntervalSince1970 * 360).truncatingRemainder(dividingBy: 360), endAngle: CGFloat(Date().timeIntervalSince1970 * 360).truncatingRemainder(dividingBy: 360) + 270)
      p.lineWidth = 1.6
      NSColor.secondaryLabelColor.setStroke()
      p.stroke()
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 30) { [weak self] in self?.needsDisplay = true }
      x += 20
    } else if let img = tab.favicon {
      img.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      x += 20
    }
    let showClose = on || hovering
    let title = tab.label ?? "New tab"
    let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5),
                                                .foregroundColor: on ? NSColor.labelColor : NSColor.secondaryLabelColor,
                                                .paragraphStyle: para]
    let h = (title as NSString).size(withAttributes: attrs).height
    (title as NSString).draw(in: NSRect(x: x, y: (bounds.height - h) / 2, width: bounds.width - x - (showClose ? 24 : 8), height: h),
                             withAttributes: attrs)
    if showClose, let img = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close tab") {
      let cfg = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        .applying(.init(paletteColors: [on ? .labelColor : .secondaryLabelColor]))
      img.withSymbolConfiguration(cfg)?.draw(in: closeGlyph)
    }
  }

  override func mouseDown(with event: NSEvent) {
    guard let tab else { return }
    if event.modifierFlags.contains(.control) {
      NSMenu.popUpContextMenu(TabMenu.make(for: tab), with: event, for: self)
      return
    }
    let p = convert(event.locationInWindow, from: nil)
    if (tab.isActive || hovering) && closeRect.insetBy(dx: -3, dy: -3).contains(p) {
      tab.panel.closeTab(tab)
      return
    }
    tab.panel.select(tab)
    dragStart = event.locationInWindow
    originX = frame.minX
  }

  override func mouseDragged(with event: NSEvent) {
    guard let start = dragStart, let strip = superview as? TabStrip, let tab else { return }
    let dx = event.locationInWindow.x - start.x
    if !dragging && abs(dx) < 4 { return }
    dragging = true
    frame.origin.x = max(0, min(strip.bounds.width - frame.width, originX + dx))
    let target = strip.geometry.slot(at: frame.midX)
    if let i = tab.panel.tabs.firstIndex(where: { $0 === tab }), i != target {
      tab.panel.move(tab, to: target)
    }
    strip.layoutTabs()
  }

  override func mouseUp(with event: NSEvent) {
    dragStart = nil
    if dragging { dragging = false; (superview as? TabStrip)?.layoutTabs() }
  }

  override func otherMouseUp(with event: NSEvent) {
    if event.buttonNumber == 2, let tab { tab.panel.closeTab(tab) }
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    guard let tab else { return nil }
    return TabMenu.make(for: tab)
  }
}

/// The menu a right-click on a tab opens. Its shortcuts are the ones the panel's key handler already takes.
enum TabMenu {
  final class Action: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire() { run() }
  }

  static func make(for tab: Tab) -> NSMenu {
    let p = tab.panel
    let i = p.tabs.firstIndex { $0 === tab } ?? 0
    let url = URL(string: tab.address)
    let menu = NSMenu()
    menu.autoenablesItems = false
    func add(_ title: String, key: String = "", shift: Bool = false, enabled: Bool = true, _ run: @escaping () -> Void) {
      let action = Action(run)
      let item = NSMenuItem(title: title, action: #selector(Action.fire), keyEquivalent: key)
      item.target = action
      item.representedObject = action
      item.keyEquivalentModifierMask = shift ? [.command, .shift] : .command
      item.isEnabled = enabled
      menu.addItem(item)
    }
    add("New Tab", key: "t") { p.addTab("", select: true); p.focusURL() }
    menu.addItem(.separator())
    add("Reload", key: "r") { tab.web.reload() }
    add("Duplicate Tab", enabled: url != nil) { p.duplicate(tab) }
    add("Copy Link", enabled: url != nil) {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(tab.address, forType: .string)
    }
    add("Open in \(fallbackName())", enabled: url != nil) { if let url { Links.forward(url) } }
    add("Move Tab to New Pane", enabled: p.tabs.count > 1) { p.moveToNewPane(tab) }
    menu.addItem(.separator())
    add("Close Tab", key: "w") { p.closeTab(tab) }
    add("Close Other Tabs", enabled: p.tabs.count > 1) { p.closeOthers(tab) }
    add("Close Tabs to the Right", enabled: i < p.tabs.count - 1) { p.closeToTheRight(tab) }
    menu.addItem(.separator())
    add("Reopen Closed Tab", key: "t", shift: true, enabled: !p.closed.isEmpty) { p.reopenClosed() }
    return menu
  }

  /// The browser that links from outside Rex go to, by its name, such as "Google Chrome".
  static func fallbackName() -> String {
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Links.fallbackID) else { return "Default Browser" }
    return FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
  }
}

/// Each pane's tabs on disk, so a restart of RexWeb brings them all back.
enum TabStore {
  static let dir = Config.dir.appendingPathComponent("tabs")

  static func file(_ block: String) -> URL { dir.appendingPathComponent("\(block).json") }

  static func save(_ p: Panel) {
    guard !p.tabs.isEmpty else { return }
    let urls = p.tabs.map(\.address)
    let numbers = p.tabs.map { Int($0.id.split(separator: ".").last ?? "") ?? 0 }
    let active = p.tabs.firstIndex { $0 === p.active } ?? 0
    guard let data = try? JSONSerialization.data(withJSONObject: ["urls": urls, "numbers": numbers, "active": active]) else { return }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? data.write(to: file(p.id), options: .atomic)
  }

  static func load(_ block: String) -> (urls: [String], numbers: [Int?], active: Int)? {
    guard let data = try? Data(contentsOf: file(block)),
          let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let urls = o["urls"] as? [String], !urls.isEmpty else { return nil }
    let saved = o["numbers"] as? [Int] ?? []
    let numbers = urls.indices.map { i in i < saved.count && saved[i] > 0 ? saved[i] : nil }
    return (urls, numbers, o["active"] as? Int ?? 0)
  }

  static func remove(_ block: String) { try? FileManager.default.removeItem(at: file(block)) }
}

final class Popup: NSObject, WKUIDelegate, WKNavigationDelegate, NSWindowDelegate {
  let web: WKWebView
  let window: NSWindow
  var onClose: (() -> Void)?

  init(configuration: WKWebViewConfiguration, features: WKWindowFeatures, parent: NSWindow) {
    let w = CGFloat(features.width?.doubleValue ?? 520), h = CGFloat(features.height?.doubleValue ?? 680)
    web = WKWebView(frame: NSRect(x: 0, y: 0, width: w, height: h), configuration: configuration)
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    super.init()
    window.isReleasedWhenClosed = false
    window.contentView = web
    window.delegate = self
    web.uiDelegate = self
    web.navigationDelegate = self
    web.isInspectable = true
    let pf = parent.frame
    window.setFrameOrigin(NSPoint(x: pf.midX - w / 2, y: pf.midY - h / 2))
    window.level = .floating
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  func webViewDidClose(_ webView: WKWebView) { window.close() }
  func windowWillClose(_ n: Notification) { onClose?() }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { window.title = webView.title ?? "" }
}

enum ChromeCookies {
  static let root = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Google/Chrome")

  static func database(profile: String?) throws -> URL {
    let fm = FileManager.default
    let profiles = profile.map { [$0] } ?? ((try? fm.contentsOfDirectory(atPath: root.path)) ?? [])
    var found: [(URL, Date)] = []
    for p in profiles {
      for name in ["Network/Cookies", "Cookies"] {
        let u = root.appendingPathComponent(p).appendingPathComponent(name)
        if let a = try? fm.attributesOfItem(atPath: u.path), let d = a[.modificationDate] as? Date { found.append((u, d)) }
      }
    }
    guard let newest = found.max(by: { $0.1 < $1.1 }) else {
      throw NSError(domain: "rexweb", code: 1, userInfo: [NSLocalizedDescriptionKey: "no Chrome cookies database found"])
    }
    return newest.0
  }

  /// Reads "Chrome Safe Storage" in RexWeb's own process, so the Keychain's "Always Allow" goes to RexWeb.app and not to a shared tool such as /usr/bin/security.
  static func key() throws -> Data {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "Chrome Safe Storage",
      kSecAttrAccount as String: "Chrome",
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data,
          case let secret = String(decoding: data, as: UTF8.self), !secret.isEmpty else {
      let why = SecCopyErrorMessageString(status, nil) as String? ?? "status \(status)"
      throw NSError(domain: "rexweb", code: 2, userInfo: [NSLocalizedDescriptionKey: "couldn't read Chrome Safe Storage from the Keychain: \(why)"])
    }
    var derived = Data(count: 16)
    let salt = Array("saltysalt".utf8)
    _ = derived.withUnsafeMutableBytes { d in
      CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.utf8.count, salt, salt.count,
                           CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003, d.bindMemory(to: UInt8.self).baseAddress, 16)
    }
    return derived
  }

  static func decrypt(_ blob: Data, key: Data, integrityPrefix: Bool) -> String? {
    guard blob.count > 3, let tag = String(data: blob.prefix(3), encoding: .ascii), tag == "v10" || tag == "v20" else { return nil }
    let cipher = blob.dropFirst(3)
    var out = Data(count: cipher.count + kCCBlockSizeAES128)
    var moved = 0
    let iv = [UInt8](repeating: 0x20, count: 16)
    let outCount = out.count
    let status = out.withUnsafeMutableBytes { o in
      cipher.withUnsafeBytes { c in
        key.withUnsafeBytes { k in
          CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                  k.baseAddress, key.count, iv, c.baseAddress, cipher.count, o.baseAddress, outCount, &moved)
        }
      }
    }
    guard status == kCCSuccess else { return nil }
    var plain = out.prefix(moved)
    if integrityPrefix { plain = plain.dropFirst(32) }
    return String(data: plain, encoding: .utf8)
  }

  static func read(profile: String?, domains: [String]) throws -> (cookies: [HTTPCookie], skipped: Int) {
    let src = try database(profile: profile)
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rexweb-cookies-\(UUID().uuidString)")
    try FileManager.default.copyItem(at: src, to: tmp)
    defer { try? FileManager.default.removeItem(at: tmp) }
    var db: OpaquePointer?
    guard sqlite3_open_v2(tmp.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      throw NSError(domain: "rexweb", code: 3, userInfo: [NSLocalizedDescriptionKey: "couldn't open Chrome's cookies database"])
    }
    defer { sqlite3_close(db) }
    func query(_ sql: String, _ row: (OpaquePointer) -> Void) {
      var st: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return }
      while sqlite3_step(st) == SQLITE_ROW { row(st) }
      sqlite3_finalize(st)
    }
    var version = 0
    query("SELECT value FROM meta WHERE key = 'version'") { version = Int(String(cString: sqlite3_column_text($0, 0))) ?? 0 }
    let k = try key()
    let now = Date()
    var cookies: [HTTPCookie] = []
    var skipped = 0
    let wanted = domains.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
    query("SELECT host_key, name, path, is_secure, is_httponly, expires_utc, encrypted_value, samesite FROM cookies") { st in
      let host = String(cString: sqlite3_column_text(st, 0))
      let bare = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
      if !wanted.isEmpty && !wanted.contains(where: { bare == $0 || bare.hasSuffix("." + $0) }) { return }
      let len = Int(sqlite3_column_bytes(st, 6))
      guard len > 0, let ptr = sqlite3_column_blob(st, 6) else { return }
      guard let value = decrypt(Data(bytes: ptr, count: len), key: k, integrityPrefix: version >= 24) else { skipped += 1; return }
      let expiresUTC = sqlite3_column_int64(st, 5)
      var props: [HTTPCookiePropertyKey: Any] = [
        .domain: host, .name: String(cString: sqlite3_column_text(st, 1)), .value: value,
        .path: { let p = String(cString: sqlite3_column_text(st, 2)); return p.isEmpty ? "/" : p }(),
      ]
      if expiresUTC > 0 {
        let expires = Date(timeIntervalSince1970: Double(expiresUTC - 11_644_473_600_000_000) / 1e6)
        if expires < now { return }
        props[.expires] = expires
      }
      if sqlite3_column_int(st, 3) == 1 { props[.secure] = "TRUE" }
      if sqlite3_column_int(st, 4) == 1 { props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
      switch sqlite3_column_int(st, 7) {
      case 0: props[.sameSitePolicy] = "none"
      case 1: props[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax.rawValue
      case 2: props[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteStrict.rawValue
      default: break
      }
      if let c = HTTPCookie(properties: props) { cookies.append(c) }
    }
    return (cookies, skipped)
  }
}

struct RexWindow { let number: Int; let name: String; let bounds: CGRect }

final class Tracker {
  var views: [String: [String: Any]] = [:]
  var displayed: [String: Bool] = [:]
  var grids: [String: Rex.Grid] = [:]
  var windowSession: [Int: String] = [:]
  var pendingPair: (Int, String)?
  var focusedSession: String?
  var refreshing = Set<String>()
  var dirty = Set<String>()
  var streams: [String: Process] = [:]
  var rexWasActive = false
  var insets = RexChrome.read()
  let ax = AXPanes()

  func start() {
    ax.start()
    Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
    Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
      self?.insets = RexChrome.read()
      self?.learnWindows()
    }
    Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.refreshAll() }
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
      self?.tick()
    }
  }

  /// Follows the session's events, refreshing on each one that can move a pane, until no browser pane is left in it.
  func watch(_ session: String) {
    guard streams[session] == nil else { return }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: config.rexBin)
    p.arguments = ["events", "-s", session, "--json"]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    var pending = Data()
    out.fileHandleForReading.readabilityHandler = { [weak self] h in
      let d = h.availableData
      if d.isEmpty { return }
      pending.append(d)
      var moved = false
      while let nl = pending.firstIndex(of: UInt8(ascii: "\n")) {
        if RexEvent.changesLayout(pending[pending.startIndex..<nl]) { moved = true }
        pending.removeSubrange(pending.startIndex...nl)
      }
      if moved { DispatchQueue.main.async { self?.refresh(session) } }
    }
    p.terminationHandler = { [weak self] _ in
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        guard let self else { return }
        self.streams[session] = nil
        if App.shared.panels.values.contains(where: { $0.session == session }) { self.watch(session) }
      }
    }
    do { try p.run(); streams[session] = p } catch { log("events failed: \(error)") }
  }

  func refreshAll() {
    let sessions = Set(App.shared.panels.values.map(\.session))
    for (s, p) in streams where !sessions.contains(s) { p.terminate() }
    for s in sessions { watch(s); refresh(s) }
  }

  func refresh(_ session: String) {
    if refreshing.contains(session) { dirty.insert(session); return }
    refreshing.insert(session)
    let ids = App.shared.panels.values.filter { $0.session == session }.map(\.id)
    Rex.queue.async {
      let v = Rex.view(session)
      var shown: [String: Bool] = [:]
      var grids: [String: Rex.Grid] = [:]
      for id in ids {
        guard let sz = Rex.size(block: id, session: session) else { continue }
        shown[id] = sz.displayed
        if let g = sz.grid { grids[id] = g }
      }
      DispatchQueue.main.async {
        self.refreshing.remove(session)
        for (id, d) in shown { self.displayed[id] = d }
        for (id, g) in grids { self.grids[id] = g }
        if let v { self.views[session] = v; self.reconcile(session) }
        if self.dirty.remove(session) != nil { self.refresh(session) }
      }
    }
  }

  func reconcile(_ session: String) {
    guard let v = views[session] else { return }
    let ids = Set(Tracker.allBlockIDs(v))
    for p in App.shared.panels.values where p.session == session && !ids.contains(p.id) {
      App.shared.closePanel(p.id)
    }
  }

  static func allBlockIDs(_ v: [String: Any]) -> [String] {
    var out: [String] = []
    for w in v["windows"] as? [[String: Any]] ?? [] {
      for l in w["layers"] as? [[String: Any]] ?? [] {
        for b in l["blocks"] as? [[String: Any]] ?? [] { if let id = b["block_id"] as? String { out.append(id) } }
      }
    }
    return out
  }

  /// Rex's layer-0 windows, front to back: `rex` holds its main windows, `popovers` the rest
  /// (session switcher, activity list, find bar, ...). `order` is every on-screen window number.
  static func rexWindows() -> (rex: [RexWindow], popovers: [RexWindow], order: [Int], others: [RexWindow]) {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var all: [RexWindow] = []
    var order: [Int] = []
    var others: [RexWindow] = []
    for w in list {
      guard let n = w[kCGWindowNumber as String] as? Int else { continue }
      order.append(n)
      let owner = w[kCGWindowOwnerName as String] as? String ?? ""
      let layer = w[kCGWindowLayer as String] as? Int ?? 0
      if layer == 0, owner != "RexWeb", owner != "Rex", !owner.hasPrefix("Rex "),
         let bd = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: bd) {
        others.append(RexWindow(number: n, name: owner, bounds: r))
      }
      guard layer == 0, owner == "Rex" || owner.hasPrefix("Rex ") else { continue }
      guard let bd = w[kCGWindowBounds as String] as? NSDictionary,
            let r = CGRect(dictionaryRepresentation: bd) else { continue }
      all.append(RexWindow(number: n, name: w[kCGWindowName as String] as? String ?? "", bounds: r))
    }
    // Rex's popovers, such as the session switcher, are unnamed windows over a Rex window.
    // Leave them out, or a pane's panel gets fitted into one.
    let big = all.filter { $0.bounds.width > 200 && $0.bounds.height > 200 }
    let named = big.contains { !$0.name.isEmpty }
    let rex = big.enumerated().filter { i, w in
      w.name.isEmpty ? !named && !big[(i + 1)...].contains { $0.bounds.contains(w.bounds) } : true
    }.map(\.element)
    let main = Set(rex.map(\.number))
    return (rex, all.filter { !main.contains($0.number) }, order, others)
  }

  static func placement(of id: String, in view: [String: Any]) -> (rect: CGRect, floating: Bool, window: [String: Any])? {
    guard let active = view["active_window_id"] as? String,
          let windows = view["windows"] as? [[String: Any]],
          let win = windows.first(where: { w in
            (w["layers"] as? [[String: Any]] ?? []).contains { l in
              (l["blocks"] as? [[String: Any]] ?? []).contains { $0["block_id"] as? String == id }
            }
          }),
          win["window_id"] as? String == active else { return nil }
    if let z = win["zoomed_block_id"] as? String, !z.isEmpty {
      return z == id ? (CGRect(x: 0, y: 0, width: 1, height: 1), false, win) : nil
    }
    for l in win["layers"] as? [[String: Any]] ?? [] {
      if let r = find(id, in: l["layout"]) {
        if l["kind"] as? String == "tiled" { return (r, false, win) }
        if (l["state"] as? String) == "minimized" { return nil }
        return (r, true, win)
      }
    }
    return nil
  }

  static func rect(_ any: Any?) -> CGRect? {
    guard let a = any as? [NSNumber], a.count == 4 else { return nil }
    return CGRect(x: a[0].doubleValue, y: a[1].doubleValue, width: a[2].doubleValue, height: a[3].doubleValue)
  }

  static func find(_ id: String, in node: Any?) -> CGRect? {
    if let d = node as? [String: Any] {
      if d["block_id"] as? String == id { return rect(d["rect"]) }
      for (_, v) in d { if let r = find(id, in: v) { return r } }
    } else if let a = node as? [Any] {
      for v in a { if let r = find(id, in: v) { return r } }
    }
    return nil
  }

  func tick() {
    let panels = App.shared.panels.values
    if panels.isEmpty { return }
    let (rexWins, popovers, order, others) = Tracker.rexWindows()
    let popoverNumbers = Set(popovers.map(\.number))
    let rexActive = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.hasPrefix("com.superlogical.rex") == true
    let primaryHeight = NSScreen.screens.first?.frame.height ?? 0

    for p in panels {
      guard displayed[p.id] == true, let v = views[p.session], let place = Tracker.placement(of: p.id, in: v) else { hide(p); continue }
      let ins = insets
      let frac = place.rect
      guard let rw = window(for: p, place, v, rexWins, primaryHeight) else { hide(p); continue }

      let key = PaneLayout.shape(of: place.window, floating: place.floating, rexWindow: rw.number, insets: "\(ins)")
      if key != p.layoutKey {
        p.layoutKey = key
        p.settleUntil = Date().addingTimeInterval(0.4)
        if p.window.isKeyWindow { p.pendingFocus = true }
      }
      if Date() < p.settleUntil { hide(p); continue }
      let (layoutBody, radius) = Tracker.body(frac, floating: place.floating, in: rw.bounds, ins)
      let body: CGRect
      switch ax.body(of: p.id, labels: p.rexLabels, expected: layoutBody, shape: key) {
      case .live(let r): body = r
      case .notShown: hide(p); continue
      case .unknown: body = layoutBody
      }
      if let l = p.window.contentView?.layer, l.cornerRadius != CGFloat(radius) { l.cornerRadius = CGFloat(radius) }
      guard body.width > 20, body.height > 20 else { hide(p); continue }
      let x0 = (body.minX).rounded(.up), x1 = (body.maxX).rounded(.down)
      let y0 = (body.minY).rounded(.up), y1 = (body.maxY).rounded(.down)
      let ns = PaneMatch.nsRect(fromScreen: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), primaryHeight: primaryHeight)
      if ns != p.lastFrame { p.window.setFrame(ns, display: true); p.lastFrame = ns }

      let front: FrontApp = rexActive ? .rex : NSApp.isActive ? .rexWeb : .other
      let paneRect = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
      let covering = Set(others.filter { $0.bounds.intersects(paneRect) }.map(\.number))
      let level: NSWindow.Level = Stacking.floats(rexWindow: rw.number, rexWindows: rexWins.map(\.number), order: order, frontApp: front, covering: covering) ? .floating : .normal
      if p.window.level != level { p.window.level = level }

      let mine = p.window.windowNumber
      let iMine = order.firstIndex(of: mine), iRex = order.firstIndex(of: rw.number)
      let ours = Set(App.shared.panels.values.map { $0.window.windowNumber })
      var stacked = false
      if let iMine, let iRex, iMine < iRex {
        stacked = order[(iMine + 1)..<iRex].allSatisfy { ours.contains($0) || popoverNumbers.contains($0) }
      }
      if !p.visible || !stacked { p.window.order(.above, relativeTo: rw.number) }
      // Rex's popovers are child windows of its main window. macOS orders a parent and its
      // children as one group, so the panel lands above them, not between. Cut them out instead.
      let above = iRex.map { Set(order[..<$0]) } ?? []
      p.cutOut(popovers.filter { above.contains($0.number) }.map(\.bounds), frame: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
      p.visible = true
      if p.pendingFocus {
        p.pendingFocus = false
        App.shared.focus(p)
      }

      let isFocused = LinkRoute.focusedBlock(in: v) == p.id
      if isFocused && !p.focusedInRex && rexActive {
        App.shared.focus(p)
      }
      p.focusedInRex = isFocused
    }
    rexWasActive = rexActive
  }

  func learnWindows() {
    let wins = Tracker.rexWindows().rex
    let live = Set(wins.map(\.number))
    windowSession = windowSession.filter { live.contains($0.key) }
    focusedSession = LinkRoute.session(fromPreference: RexChrome.value("lastFocusedSession"))
    let rexActive = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.hasPrefix("com.superlogical.rex") == true
    guard rexActive, let front = wins.first, let session = focusedSession else { pendingPair = nil; return }
    if let p = pendingPair, p.0 == front.number, p.1 == session {
      windowSession = windowSession.filter { $0.value != session }
      windowSession[front.number] = session
    }
    pendingPair = (front.number, session)
  }

  func window(for p: Panel, _ place: (rect: CGRect, floating: Bool, window: [String: Any]), _ v: [String: Any], _ rexWins: [RexWindow], _ primaryHeight: CGFloat) -> RexWindow? {
    let label = v["label"] as? String ?? ""
    if let w = rexWins.first(where: { !$0.name.isEmpty && ($0.name == label || $0.name.hasSuffix(" - \(label)")) }) { return w }
    if let w = rexWins.first(where: { windowSession[$0.number] == p.session }) { return w }
    guard p.session == focusedSession else { return nil }
    let free = rexWins.filter { windowSession[$0.number] == nil }
    if free.count == 1 { return free[0] }
    guard free.count > 1, let g = grids[p.id] else { return nil }
    let ranked = free.map { ($0, score($0)) }.sorted { $0.1 < $1.1 }
    return ranked[1].1 - ranked[0].1 > 2 ? ranked[0].0 : nil
    func score(_ w: RexWindow) -> Double {
      let body = Tracker.body(place.rect, floating: place.floating, in: w.bounds, insets).body
      let s = Tracker.scale(at: w.bounds, primaryHeight: primaryHeight)
      return abs(body.width - g.columns * g.cellWidth / s) + abs(body.height - g.rows * g.cellHeight / s)
    }
  }

  static func body(_ frac: CGRect, floating: Bool, in b: CGRect, _ ins: Insets) -> (body: CGRect, radius: Double) {
    let area = floating
      ? CGRect(x: b.minX + ins.floatLeft, y: b.minY + ins.floatTop,
               width: b.width - ins.floatLeft - ins.floatRight, height: b.height - ins.floatTop)
      : CGRect(x: b.minX + ins.left, y: b.minY + ins.top,
               width: b.width - ins.left - ins.right, height: b.height - ins.top - ins.bottom)
    var card = CGRect(x: area.minX + frac.minX * area.width, y: area.minY + frac.minY * area.height,
                      width: frac.width * area.width, height: frac.height * area.height)
    var header = ins.header, radius = ins.radius
    if floating {
      card = card.insetBy(dx: 2, dy: 2)
      header = ins.floatHeader; radius = 10
    } else {
      let g = ins.gap / 2, eps = 0.001
      if frac.minX > eps { card.origin.x += g; card.size.width -= g }
      if frac.maxX < 1 - eps { card.size.width -= g }
      if frac.minY > eps { card.origin.y += g; card.size.height -= g }
      if frac.maxY < 1 - eps { card.size.height -= g }
    }
    return (CGRect(x: card.minX, y: card.minY + header, width: card.width, height: card.height - header), radius)
  }

  static func scale(at r: CGRect, primaryHeight: CGFloat) -> Double {
    let center = NSPoint(x: r.midX, y: primaryHeight - r.midY)
    return Double(NSScreen.screens.first { $0.frame.contains(center) }?.backingScaleFactor ?? 2)
  }

  func hide(_ p: Panel) {
    if p.visible { p.window.orderOut(nil); p.visible = false }
  }
}

final class Server {
  var listener: NWListener!

  static func refuse(method: String, path: String, headers: [String: String]) -> (Int, String)? {
    if headers["origin"] != nil || headers["sec-fetch-site"] != nil || headers["sec-fetch-mode"] != nil {
      return (403, "rexweb doesn't accept requests from web pages")
    }
    let host = headers["host"] ?? ""
    guard host == "127.0.0.1:\(config.port)" || host == "localhost:\(config.port)" else {
      return (403, "rexweb only accepts requests to 127.0.0.1:\(config.port)")
    }
    guard method == "POST" else { return (405, "use POST") }
    let route = path.split(separator: "?").first.map(String.init) ?? path
    if route == "/health" { return nil }
    guard Auth.matches(headers["x-rexweb-token"]) else {
      return (401, "missing or wrong token; send the contents of ~/.rexweb/token in an x-rexweb-token header")
    }
    return nil
  }

  func start() {
    do {
      let params = NWParameters.tcp
      params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(config.port))!)
      params.allowLocalEndpointReuse = true
      listener = try NWListener(using: params)
    } catch { log("listen failed: \(error)"); exit(1) }
    listener.newConnectionHandler = { conn in
      conn.start(queue: .main)
      self.read(conn, Data())
    }
    listener.stateUpdateHandler = { st in
      if case .failed(let e) = st { log("listener failed: \(e)"); exit(1) }
    }
    listener.start(queue: .main)
  }

  func read(_ conn: NWConnection, _ sofar: Data) {
    conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 22) { data, _, done, _ in
      var buf = sofar
      if let data { buf.append(data) }
      guard let split = buf.range(of: Data("\r\n\r\n".utf8)) else {
        return done ? conn.cancel() : self.read(conn, buf)
      }
      let head = String(decoding: buf[..<split.lowerBound], as: UTF8.self)
      let lines = head.split(separator: "\r\n")
      var headers: [String: String] = [:]
      for line in lines.dropFirst() {
        guard let c = line.firstIndex(of: ":") else { continue }
        headers[line[..<c].lowercased()] = line[line.index(after: c)...].trimmingCharacters(in: .whitespaces)
      }
      let length = Int(headers["content-length"] ?? "") ?? 0
      let body = buf[split.upperBound...]
      if body.count < length && !done { return self.read(conn, buf) }
      let request = lines.first?.split(separator: " ") ?? []
      let method = request.first.map(String.init) ?? ""
      let path = request.dropFirst().first.map(String.init) ?? "/"
      let respond = { (status: Int, out: Any) in
        let bytes = (try? JSONSerialization.data(withJSONObject: out, options: [.fragmentsAllowed])) ?? Data("{}".utf8)
        let top = "HTTP/1.1 \(status) X\r\ncontent-type: application/json\r\ncontent-length: \(bytes.count)\r\nconnection: close\r\n\r\n"
        conn.send(content: Data(top.utf8) + bytes, completion: .contentProcessed { _ in conn.cancel() })
      }
      if let refusal = Server.refuse(method: method, path: path, headers: headers) { return respond(refusal.0, ["error": refusal.1]) }
      let input = (try? JSONSerialization.jsonObject(with: Data(body))) as? [String: Any] ?? [:]
      App.shared.handle(path: path, input: input, reply: respond)
    }
  }
}

enum JS {
  static let snapshot = #"""
  const max = args.max || 400;
  const sel = 'a[href],button,input,textarea,select,summary,[role=button],[role=link],[role=checkbox],[role=tab],[role=menuitem],[role=option],[role=switch],[contenteditable=""],[contenteditable=true],[onclick],[tabindex]:not([tabindex="-1"])';
  const vis = el => { const r = el.getBoundingClientRect(); const s = getComputedStyle(el);
    return r.width > 0 && r.height > 0 && s.visibility !== 'hidden' && s.display !== 'none'; };
  const name = el => (el.getAttribute('aria-label') || el.labels?.[0]?.innerText || el.innerText || el.value ||
    el.getAttribute('placeholder') || el.getAttribute('title') || el.getAttribute('alt') || el.getAttribute('name') || '')
    .replace(/\s+/g, ' ').trim().slice(0, 80);
  document.querySelectorAll('[data-rexweb-ref]').forEach(e => e.removeAttribute('data-rexweb-ref'));
  const lines = []; let n = 0;
  for (const el of document.querySelectorAll(sel)) {
    if (n >= max || !vis(el)) continue;
    const ref = 'e' + (++n); el.setAttribute('data-rexweb-ref', ref);
    const tag = el.tagName.toLowerCase();
    const role = el.getAttribute('role') || (tag === 'a' ? 'link' : tag === 'input' ? (el.type || 'text') : tag);
    let extra = '';
    if (tag === 'a') extra = ' -> ' + el.getAttribute('href');
    if ('checked' in el && (el.type === 'checkbox' || el.type === 'radio')) extra += el.checked ? ' [checked]' : ' [ ]';
    if ((tag === 'textarea' || (tag === 'input' && !['checkbox','radio','password','hidden','submit','button'].includes(el.type))) && el.value) extra += ' value=' + JSON.stringify(el.value.slice(0, 60));
    if (el.disabled) extra += ' [disabled]';
    lines.push(`[${ref}] ${role} "${name(el)}"${extra}`);
  }
  const text = (document.body?.innerText || '').replace(/\n{3,}/g, '\n\n').slice(0, args.textMax || 6000);
  return { url: location.href, title: document.title, elements: lines.join('\n'), text };
  """#

  static let resolve = #"""
  const t = args.target;
  const el = /^@?e\d+$/.test(t) ? document.querySelector(`[data-rexweb-ref="${t.replace('@','')}"]`) : document.querySelector(t);
  if (!el) return { error: 'no element for ' + t + ' (run snapshot first for e-refs)' };
  el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
  const r = el.getBoundingClientRect();
  return { x: r.left + r.width / 2, y: r.top + r.height / 2, tag: el.tagName.toLowerCase() };
  """#

  static let fill = #"""
  const t = args.target;
  let el = t ? (/^@?e\d+$/.test(t) ? document.querySelector(`[data-rexweb-ref="${t.replace('@','')}"]`) : document.querySelector(t)) : document.activeElement;
  if (!el) return { error: 'no element for ' + t };
  el.focus();
  if (el.isContentEditable) {
    const range = document.createRange();
    range.selectNodeContents(el);
    const sel = window.getSelection();
    sel.removeAllRanges(); sel.addRange(range);
    if (args.clear) { document.execCommand('delete'); } else { sel.collapseToEnd(); }
    return { native: true };
  } else {
    const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : el instanceof HTMLSelectElement ? HTMLSelectElement.prototype : HTMLInputElement.prototype;
    const set = Object.getOwnPropertyDescriptor(proto, 'value').set;
    set.call(el, (args.clear ? '' : el.value) + args.text);
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }
  if (args.submit) {
    const f = el.form; if (f) { f.requestSubmit ? f.requestSubmit() : f.submit(); }
    else el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, bubbles: true }));
  }
  return { ok: true };
  """#

  static func evaluate(_ code: String, asExpression: Bool) -> String {
    let body = asExpression ? "return (\n\(code)\n);" : code
    return """
    const __v = await (async () => { \(body) })();
    try { return JSON.parse(JSON.stringify(__v === undefined ? null : __v)); } catch (e) { return String(__v); }
    """
  }

  static let exists = #"""
  if (args.selector) return !!document.querySelector(args.selector);
  if (args.text) return (document.body?.innerText || '').includes(args.text);
  return document.readyState === 'complete';
  """#
}

enum Links {
  static let fallbackFile = Config.dir.appendingPathComponent("fallback-browser")
  static let selfID = Bundle.main.bundleIdentifier ?? "dev.coey.rexweb"

  static var fallbackID: String {
    if !config.fallbackBrowser.isEmpty { return config.fallbackBrowser }
    if let saved = try? String(contentsOf: fallbackFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
       !saved.isEmpty { return saved }
    for id in ["com.google.Chrome", "com.apple.Safari"] where NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil {
      return id
    }
    return "com.apple.Safari"
  }

  /// Whether a link came from Rex: the sender, or the process that started it, is Rex or runs from
  /// inside a Rex app bundle. A shell's `open` in a Rex pane is two steps away, so it doesn't count.
  static func fromRex(_ pid: pid_t) -> Bool {
    var p = pid
    for _ in 0..<2 where p > 1 {
      let bundle = NSRunningApplication(processIdentifier: p)?.bundleIdentifier ?? ""
      var buf = [CChar](repeating: 0, count: 4096)
      let path = proc_pidpath(p, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
      if bundle.hasPrefix("com.superlogical.rex") || path.range(of: #"/Rex( Beta)?\.app/"#, options: .regularExpression) != nil {
        return true
      }
      p = parent(of: p)
    }
    return false
  }

  static func parent(of pid: pid_t) -> pid_t {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.size
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
    return info.kp_eproc.e_ppid
  }

  static func forward(_ url: URL) {
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: fallbackID)
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") else {
      log("no browser to pass \(url) to"); return
    }
    NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
  }

  static func openInRex(_ url: URL) {
    CFPreferencesAppSynchronize(RexChrome.domain)
    guard let session = LinkRoute.session(fromPreference: RexChrome.value("lastFocusedSession")) else {
      log("no focused Rex session, so \(url.host ?? "") goes to the fallback browser")
      forward(url); return
    }
    if config.openMode == "tab" {
      let panes = App.shared.panels.values.map { LinkPane(id: $0.id, session: $0.session, lastActive: $0.lastActive) }
      if let id = LinkRoute.pane(in: session, of: panes), let p = App.shared.panels[id] {
        p.addTab(url.absoluteString, select: true)
        App.shared.focus(p)
        return
      }
    }
    let pane = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/rexweb-pane").path
    Rex.queue.async {
      let args = LinkRoute.newPaneArgs(session: session, view: Rex.view(session), linkTarget: config.linkTarget)
        + ["--shell=none", "--label", "browser", "--", "env", "REXWEB_FOCUS=true", pane, url.absoluteString]
      let (output, error) = Rex.call(args)
      if output == nil {
        DispatchQueue.main.async {
          log("rex \(args.prefix(5).joined(separator: " ")) failed: \(error.isEmpty ? "no message" : error)")
          forward(url)
        }
      }
    }
  }

  static func makeDefault(_ on: Bool, done: @escaping (String?) -> Void) {
    let probe = URL(string: "https://example.com")!
    let target: URL
    if on {
      if let current = NSWorkspace.shared.urlForApplication(toOpen: probe),
         let id = Bundle(url: current)?.bundleIdentifier, id != selfID {
        try? id.write(to: fallbackFile, atomically: true, encoding: .utf8)
      }
      target = Bundle.main.bundleURL
    } else {
      guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: fallbackID) else { return done("no browser to restore") }
      target = app
    }
    let wanted = Bundle(url: target)?.bundleIdentifier
    let check = { (err: Error?) in
      DispatchQueue.main.async {
        let now = ["http", "https"].map { NSWorkspace.shared.urlForApplication(toOpen: URL(string: "\($0)://example.com")!).flatMap { Bundle(url: $0)?.bundleIdentifier } }
        done(now.allSatisfy { $0 == wanted } ? nil : (err?.localizedDescription ?? "macOS didn't change the default browser"))
      }
    }
    NSWorkspace.shared.setDefaultApplication(at: target, toOpenURLsWithScheme: "http") { _ in
      NSWorkspace.shared.setDefaultApplication(at: target, toOpenURLsWithScheme: "https") { check($0) }
    }
  }
}

final class App: NSObject, NSApplicationDelegate {
  static let shared = App()
  var panels: [String: Panel] = [:]
  let tracker = Tracker()
  let server = Server()

  func applicationWillFinishLaunching(_ n: Notification) {
    NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURLEvent(_:reply:)),
                                                 forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
  }

  @objc func handleURLEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
    guard let raw = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: raw) else { return }
    let pid = event.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value ?? 0
    if Links.fromRex(pid) { Links.openInRex(url) } else { Links.forward(url) }
  }

  /// HTML files opened with RexWeb (it's registered for them) and URLs AppKit hands over. Only Rex's own get a pane, as with link clicks.
  func application(_ sender: NSApplication, open urls: [URL]) {
    let pid = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value ?? 0
    let fromRex = Links.fromRex(pid)
    urls.forEach { fromRex ? Links.openInRex($0) : Links.forward($0) }
  }

  func applicationDidFinishLaunching(_ n: Notification) {
    try? FileManager.default.createDirectory(at: Config.dir, withIntermediateDirectories: true)
    _ = Auth.token
    Rex.checkVersion()
    if let e = config.configError { log(e) }
    buildMenu()
    server.start()
    tracker.start()
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.key(e) == true ? nil : e }
    log("listening on 127.0.0.1:\(config.port)")
  }

  func buildMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem(); main.addItem(appItem)
    let appMenu = NSMenu(); appItem.submenu = appMenu
    appMenu.addItem(withTitle: "Quit RexWeb", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let editItem = NSMenuItem(); main.addItem(editItem)
    let edit = NSMenu(title: "Edit"); editItem.submenu = edit
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    edit.addItem(.separator())
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    NSApp.mainMenu = main
  }

  var keyPanel: Panel? { panels.values.first { $0.window.isKeyWindow } }

  func key(_ e: NSEvent) -> Bool {
    guard let p = keyPanel, let t = p.active else { return false }
    let m = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let c = e.charactersIgnoringModifiers?.lowercased() ?? ""
    if m == .command {
      switch c {
      case "l": p.focusURL(); return true
      case "r": t.web.reload(); return true
      case "[": t.web.goBack(); return true
      case "]": t.web.goForward(); return true
      case "=", "+": t.web.pageZoom = min(3, t.web.pageZoom + 0.1); return true
      case "-": t.web.pageZoom = max(0.3, t.web.pageZoom - 0.1); return true
      case "0": t.web.pageZoom = 1; return true
      case "w": p.closeTab(t); return true
      case "t": p.addTab("", select: true); p.focusURL(); return true
      case "1", "2", "3", "4", "5", "6", "7", "8":
        let i = Int(c)! - 1
        if i < p.tabs.count { p.select(p.tabs[i]) }
        return true
      case "9": p.select(p.tabs[p.tabs.count - 1]); return true
      default: break
      }
    }
    if m == [.command, .shift], c == "r" { t.web.reloadFromOrigin(); return true }
    if m == [.command, .shift], c == "t" { p.reopenClosed(); return true }
    if m == [.command, .shift], c == "b" { openPane(beside: p.id, session: p.session, url: ""); return true }
    if m == [.command, .shift], ["[", "{"].contains(c) { p.cycle(-1); return true }
    if m == [.command, .shift], ["]", "}"].contains(c) { p.cycle(1); return true }
    if e.keyCode == 48, m == .control { p.cycle(1); return true }
    if e.keyCode == 48, m == [.control, .shift] { p.cycle(-1); return true }
    if m == [.control, .option] || m == [.control, .option, .function] || m == [.control, .option, .numericPad, .function] {
      let dir: String? = [123: "left", 124: "right", 125: "down", 126: "up"][Int(e.keyCode)]
      if let dir { returnToRex(p, focus: dir); return true }
    }
    if m == [.control, .option], c == "`" { returnToRex(p, focus: nil); return true }
    return false
  }

  func returnToRex(_ p: Panel, focus dir: String?) {
    p.focusedInRex = true
    activateRex()
    if let dir { Rex.async(["focus", "-s", p.session, "-b", p.id, dir]) }
  }

  func activateRex() {
    _ = NSRunningApplication.runningApplications(withBundleIdentifier: "com.superlogical.rex").first?.activate()
      ?? NSWorkspace.shared.runningApplications.first { $0.localizedName?.hasPrefix("Rex") == true && $0.activationPolicy == .regular }?.activate()
  }

  func focus(_ p: Panel) {
    p.lastActive = Date()
    guard p.visible else { p.pendingFocus = true; return }
    NSApp.activate(ignoringOtherApps: true)
    p.window.makeKey()
    if let t = p.active { p.window.makeFirstResponder(t.web) }
    if p.focusURLWhenShown { p.focusURLWhenShown = false; p.focusURL() }
  }

  func closePanel(_ id: String) {
    guard let p = panels.removeValue(forKey: id) else { return }
    tracker.ax.forget(id)
    TabStore.remove(id)
    p.close()
  }

  func openPane(beside id: String, session: String, url: String) {
    let pane = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/rexweb-pane").path
    Rex.async(["split", "-s", session, "-b", id, "--split=right", "--shell=none", "--label", "browser",
               "--", "env", "REXWEB_FOCUS=true", pane, url])
  }

  var allTabs: [Tab] { panels.values.flatMap(\.tabs) }

  /// A tab by its ID, a pane's ID (its active tab), an ID suffix, or part of a title.
  /// Without one, the active tab of the pane used last.
  func resolve(_ raw: Any?) -> Tab? {
    let s = (raw as? String) ?? ""
    if s.isEmpty { return panels.values.max { $0.lastActive < $1.lastActive }?.active }
    if let p = panels[s] { return p.active }
    if let t = allTabs.first(where: { $0.id == s }) { return t }
    let ids = allTabs.filter { $0.id.hasSuffix(s) }
    if ids.count == 1 { return ids[0] }
    let panes = panels.values.filter { $0.id.hasSuffix(s) }
    if ids.isEmpty, panes.count == 1 { return panes[0].active }
    let titled = allTabs.filter { $0.web.title?.localizedCaseInsensitiveContains(s) == true }
    return ids.isEmpty && panes.isEmpty && titled.count == 1 ? titled[0] : nil
  }

  func js(_ t: Tab, _ body: String, _ args: [String: Any], _ done: @escaping (Any?, String?) -> Void) {
    t.web.callAsyncJavaScript(body, arguments: ["args": args], in: nil, in: .page) { r in
      switch r {
      case .success(let v): done(v, nil)
      case .failure(let e): done(nil, (e as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? e.localizedDescription)
      }
    }
  }

  func handle(path: String, input: [String: Any], reply: @escaping (Int, Any) -> Void) {
    let ok = { (v: Any) in reply(200, v) }
    let fail = { (s: String) in reply(400, ["error": s]) }
    let route = path.split(separator: "?").first.map(String.init) ?? path

    switch route {
    case "/health":
      let wins = Tracker.rexWindows().rex
      return ok([
        "ok": true, "pid": ProcessInfo.processInfo.processIdentifier, "panels": panels.count,
        "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
        "port": config.port, "rex_bin": config.rexBin, "rex_version": orNull(Rex.version),
        "rex_windows": wins.count,
        "window_names": wins.isEmpty ? NSNull() as Any : wins.contains { !$0.name.isEmpty } as Any,
        "config_error": orNull(config.configError),
        "accessibility": AXIsProcessTrusted(),
      ])
    case "/list":
      let tabs = panels.values.sorted { $0.lastActive > $1.lastActive }.flatMap(\.tabs)
      return ok(["panels": tabs.map { $0.info() }])
    case "/register":
      guard let id = input["id"] as? String, let session = input["session"] as? String else { return fail("id and session required") }
      if let p = panels[id] { return ok(p.active.info()) }
      let p = Panel(id: id, session: session)
      panels[id] = p
      tracker.watch(session)
      tracker.refresh(session)
      let url = input["url"] as? String ?? ""
      if let saved = TabStore.load(id) {
        for (url, n) in zip(saved.urls, saved.numbers) { p.addTab(url, select: false, number: n, at: p.tabs.count) }
        p.select(p.tabs[max(0, min(saved.active, p.tabs.count - 1))])
      } else {
        p.addTab(url, select: true)
      }
      log("pane \(id.suffix(6)) registered with \(p.tabs.count) tab(s)")
      if input["focus"] as? Bool == true {
        p.focusURLWhenShown = url.isEmpty
        self.focus(p)
      }
      return ok(p.active.info())
    case "/tab":
      let want = input["id"] as? String ?? ""
      let session = input["session"] as? String ?? ""
      let pane: Panel?
      if !want.isEmpty {
        pane = panels[want] ?? resolve(want)?.panel
        if pane == nil { return fail("no browser pane matches \(want)") }
      } else {
        pane = panels.values.filter { session.isEmpty || $0.session == session }.max { $0.lastActive < $1.lastActive }
      }
      guard let pane else { return reply(404, ["error": "no browser pane to add a tab to"]) }
      let open = TabOpen(input: input, paneHasTabs: !pane.tabs.isEmpty)
      let url = input["url"] as? String ?? ""
      let t = pane.addTab(url, select: open.selects)
      if open.takesKeyboard {
        pane.focusURLWhenShown = url.isEmpty
        self.focus(pane)
      }
      return ok(t.info())
    case "/close":
      guard let id = input["id"] as? String else { return fail("id required") }
      if panels[id] == nil, let t = allTabs.first(where: { $0.id == id }) {
        t.panel.closeTab(t)
        return ok(["closed": id])
      }
      closePanel(id)
      return ok(["closed": id])
    case "/cookies":
      let list = input["cookies"] as? [[String: Any]] ?? []
      var n = 0
      let group = DispatchGroup()
      for item in list {
        var props: [HTTPCookiePropertyKey: Any] = [.name: item["name"] as? String ?? "", .value: item["value"] as? String ?? "",
                                                   .domain: item["domain"] as? String ?? "", .path: item["path"] as? String ?? "/"]
        if item["secure"] as? Bool == true { props[.secure] = "TRUE" }
        if let x = (item["expires"] as? NSNumber)?.doubleValue, x > 0 { props[.expires] = Date(timeIntervalSince1970: x) }
        if let c = HTTPCookie(properties: props) {
          group.enter(); n += 1
          Panel.store.httpCookieStore.setCookie(c) { group.leave() }
        }
      }
      group.notify(queue: .main) { ok(["set": n]) }
      return
    case "/links":
      let current = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? ""
      return ok(["default": current, "on": current == Links.selfID, "fallback": Links.fallbackID])
    case "/default-browser":
      let on = input["on"] as? Bool ?? true
      Links.makeDefault(on) { err in
        err == nil ? ok(["default": on ? Links.selfID : Links.fallbackID, "fallback": Links.fallbackID]) : fail(err!)
      }
      return
    case "/cookies/import":
      let domains = (input["domains"] as? [String] ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
      if let problem = CookieImport.problem(domains: domains) { return fail(problem) }
      let profile = input["profile"] as? String
      Rex.queue.async {
        do {
          let (cookies, skipped) = try ChromeCookies.read(profile: profile, domains: domains)
          DispatchQueue.main.async {
            let group = DispatchGroup()
            for c in cookies { group.enter(); Panel.store.httpCookieStore.setCookie(c) { group.leave() } }
            group.notify(queue: .main) {
              let reloadIDs = input["reload"] as? Bool == true ? self.allTabs.map { t in t.web.reload(); return t.id } : []
              ok(["imported": cookies.count, "skipped": skipped, "reloaded": reloadIDs])
            }
          }
        } catch {
          DispatchQueue.main.async { fail(error.localizedDescription) }
        }
      }
      return
    default: break
    }

    guard let t = resolve(input["id"]) else {
      return fail(panels.isEmpty ? "no browser panes; open one with `rexweb open URL`" : "no single pane matches \(input["id"] ?? "")")
    }
    let p = t.panel
    if route != "/info" { p.lastActive = Date(); t.lastActive = Date() }
    if ["/click", "/type", "/press"].contains(route), !t.isActive {
      return fail("tab \(t.id) isn't in front, so it can't take clicks or typing. Bring it forward with `rexweb focus -b \(t.id)`. eval, snapshot, and screenshot still work.")
    }

    if ["/click", "/type", "/press"].contains(route), !p.visible {
      func retry(_ left: Int) {
        if p.visible { return handle(path: path, input: input, reply: reply) }
        if left == 0 {
          return fail("this pane isn't on screen, so it can't take clicks or typing. Show its Rex window and try again. eval, snapshot, and screenshot still work.")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { retry(left - 1) }
      }
      return retry(12)
    }
    switch route {
    case "/info":
      ok(t.info())
    case "/loaded":
      var replied = false
      let timeout = (input["timeout"] as? NSNumber)?.doubleValue ?? 30
      DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
        if !replied { replied = true; reply(408, ["error": "the page was still loading after \(Int(timeout))s", "url": t.web.url?.absoluteString ?? ""]) }
      }
      t.waitForLoad { err in
        guard !replied else { return }
        replied = true
        err == nil ? ok(t.info()) : reply(502, ["error": err!, "url": t.web.url?.absoluteString ?? ""])
      }
    case "/nav", "/open":
      guard let url = input["url"] as? String else { return fail("url required") }
      t.load(url) { err in
        let e = err ?? t.refusedError
        e == nil ? ok(t.info()) : reply(502, ["error": e!, "url": url])
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        if !t.web.isLoading, let e = t.refusedError { t.finishWaiters(e) }
      }
    case "/back": t.web.goBack(); t.waitForLoad { _ in ok(t.info()) }
    case "/forward": t.web.goForward(); t.waitForLoad { _ in ok(t.info()) }
    case "/reload": t.web.reload(); t.waitForLoad { _ in ok(t.info()) }
    case "/restart": let fresh = t.panel.restart(t); fresh.waitForLoad { _ in ok(fresh.info()) }
    case "/focus": t.panel.select(t); focus(t.panel); ok(t.info())
    case "/eval":
      let code = input["js"] as? String ?? ""
      js(t, JS.evaluate(code, asExpression: true), [:]) { v, e in
        guard let e else { return ok(["value": v ?? NSNull()]) }
        if !e.contains("SyntaxError") && !e.contains("Unexpected") { return fail(e) }
        self.js(t, JS.evaluate(code, asExpression: false), [:]) { v, e in e == nil ? ok(["value": v ?? NSNull()]) : fail(e!) }
      }
    case "/snapshot":
      let args: [String: Any] = ["max": input["max"] ?? 400, "textMax": input["text_max"] ?? 6000]
      func attempt(_ left: Int) {
        js(t, JS.snapshot, args) { v, e in
          if let e { return fail(e) }
          if v == nil || v is NSNull, left > 0 {
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { attempt(left - 1) }
          }
          guard let v, !(v is NSNull) else { return fail("the page changed while it was read. Run snapshot again.") }
          ok(v)
        }
      }
      attempt(10)
    case "/click":
      js(t, JS.resolve, ["target": input["target"] as? String ?? ""]) { v, e in
        guard e == nil, let d = v as? [String: Any] else { return fail(e ?? "resolve failed") }
        if let err = d["error"] as? String { return fail(err) }
        let x = (d["x"] as? NSNumber)?.doubleValue ?? 0, y = (d["y"] as? NSNumber)?.doubleValue ?? 0
        self.nativeClick(t, x: x, y: y)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { t.waitForLoad { _ in ok(t.info()) } }
      }
    case "/type":
      js(t, JS.fill, ["target": input["target"] as? String ?? "", "text": input["text"] as? String ?? "",
                     "clear": input["clear"] as? Bool ?? false, "submit": input["submit"] as? Bool ?? false]) { v, e in
        guard e == nil else { return fail(e!) }
        if let d = v as? [String: Any], let err = d["error"] as? String { return fail(err) }
        if let d = v as? [String: Any], d["native"] as? Bool == true {
          p.window.makeFirstResponder(t.web)
          t.web.insertText(input["text"] as? String ?? "")
          if input["submit"] as? Bool == true { _ = self.nativeKey(t, "enter") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { t.waitForLoad { _ in ok(t.info()) } }
      }
    case "/press":
      guard let k = input["key"] as? String else { return fail("key required") }
      if nativeKey(t, k) { ok(["pressed": k]) } else { fail("unknown key \(k)") }
    case "/shot":
      let path = (input["path"] as? String) ?? NSTemporaryDirectory() + "rexweb-\(p.id.suffix(6))-\(Int(Date().timeIntervalSince1970)).png"
      guard path.lowercased().hasSuffix(".png") else { return fail("screenshot path must end in .png") }
      t.web.takeSnapshot(with: nil) { img, err in
        guard let img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return fail(err?.localizedDescription ?? "snapshot failed") }
        do { try png.write(to: URL(fileURLWithPath: path)); ok(["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]) }
        catch { fail(error.localizedDescription) }
      }
    case "/wait":
      let deadline = Date().addingTimeInterval((input["timeout"] as? NSNumber)?.doubleValue ?? 15)
      let args: [String: Any] = ["selector": input["selector"] as? String ?? "", "text": input["text"] as? String ?? ""]
      func poll() {
        js(t, JS.exists, args) { v, _ in
          if v as? Bool == true { return ok(t.info()) }
          if Date() > deadline { return reply(408, ["error": "timed out"]) }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: poll)
        }
      }
      t.waitForLoad { err in
        if let err { return reply(502, ["error": err, "url": t.web.url?.absoluteString ?? ""]) }
        poll()
      }
    default:
      reply(404, ["error": "unknown route \(route)"])
    }
  }

  func nativeClick(_ t: Tab, x: Double, y: Double) {
    let p = t.panel
    let zoom = t.web.pageZoom * t.web.magnification
    let pt = t.web.convert(NSPoint(x: x * zoom, y: y * zoom), to: nil)
    let t = ProcessInfo.processInfo.systemUptime
    for (type, dt) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseUp, 0.03)] {
      if let ev = NSEvent.mouseEvent(with: type, location: pt, modifierFlags: [], timestamp: t + dt,
                                     windowNumber: p.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
        p.window.sendEvent(ev)
      }
    }
  }

  func nativeKey(_ t: Tab, _ name: String) -> Bool {
    let keys: [String: (UInt16, String)] = [
      "enter": (36, "\r"), "return": (36, "\r"), "tab": (48, "\t"), "escape": (53, "\u{1b}"), "esc": (53, "\u{1b}"),
      "backspace": (51, "\u{7f}"), "delete": (117, "\u{f728}"), "space": (49, " "),
      "up": (126, "\u{f700}"), "down": (125, "\u{f701}"), "left": (123, "\u{f702}"), "right": (124, "\u{f703}"),
      "home": (115, "\u{f729}"), "end": (119, "\u{f72b}"), "pageup": (116, "\u{f72c}"), "pagedown": (121, "\u{f72d}"),
    ]
    guard let (code, chars) = keys[name.lowercased()] else { return false }
    let p = t.panel
    if p.window.firstResponder == nil || p.window.firstResponder === p.window { p.window.makeFirstResponder(t.web) }
    let t = ProcessInfo.processInfo.systemUptime
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      if let ev = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: t, windowNumber: p.window.windowNumber,
                                   context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
        p.window.sendEvent(ev)
      }
    }
    return true
  }
}
