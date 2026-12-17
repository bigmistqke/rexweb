import Foundation

func cookieImportTests() {
  expect(CookieImport.problem(domains: []) != nil, true, "an import with no --domain is refused, so not every Chrome cookie lands in RexWeb")
  expect(CookieImport.problem(domains: ["", " "]) != nil, true, "blank domains count as none")
  expect(CookieImport.problem(domains: ["github.com"]), nil, "an import names the domains it brings in")
}
