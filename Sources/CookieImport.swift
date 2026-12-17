import Foundation

/// Rules for importing Chrome's cookies into RexWeb's WebKit store, which every tab shares and any caller with the token can eval in.
enum CookieImport {
  /// Why an import can't run, or nil. Every import names its domains, so Chrome's other sign-ins stay out.
  static func problem(domains: [String]) -> String? {
    domains.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
      ? nil
      : "name the sites to import with --domain, such as --domain github.com"
  }
}
