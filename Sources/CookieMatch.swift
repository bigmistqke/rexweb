import Foundation

/// Which cookies a request RexWeb makes itself may carry, matched as a browser would (RFC 6265, 5.1.3, 5.1.4 and 5.4).
enum CookieMatch {
  /// Whether a cookie goes with a request to `url`.
  /// `domain` follows HTTPCookie: a leading dot marks a domain cookie, which subdomains get too; without it, only that host gets the cookie.
  static func sends(domain: String, path: String, secure: Bool, to url: URL) -> Bool {
    guard let host = url.host?.lowercased(), let scheme = url.scheme?.lowercased() else { return false }
    if secure && scheme != "https" { return false }
    let d = domain.lowercased()
    let hostMatches = d.hasPrefix(".")
      ? host == String(d.dropFirst()) || host.hasSuffix(d)
      : host == d
    guard hostMatches else { return false }
    let requestPath = url.path.isEmpty ? "/" : url.path
    let cookiePath = path.isEmpty ? "/" : path
    if requestPath == cookiePath { return true }
    guard requestPath.hasPrefix(cookiePath) else { return false }
    return cookiePath.hasSuffix("/") || requestPath.dropFirst(cookiePath.count).hasPrefix("/")
  }
}
