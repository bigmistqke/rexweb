import Foundation

func cookieMatchTests() {
  let gh = URL(string: "https://github.com/favicon.ico")!
  expect(CookieMatch.sends(domain: ".github.com", path: "/", secure: false, to: URL(string: "http://evilgithub.com/x.ico")!), false,
         "a cookie isn't sent to a host that only ends in the same letters")
  expect(CookieMatch.sends(domain: "github.com", path: "/", secure: false, to: URL(string: "https://api.github.com/x")!), false,
         "a host-only cookie goes to its own host, not its subdomains")
  expect(CookieMatch.sends(domain: ".github.com", path: "/", secure: false, to: URL(string: "https://api.github.com/x")!), true,
         "a domain cookie goes to subdomains on a dot boundary")
  expect(CookieMatch.sends(domain: "github.com", path: "/", secure: false, to: gh), true, "a host-only cookie goes to its own host")
  expect(CookieMatch.sends(domain: ".github.com", path: "/", secure: false, to: gh), true, "a domain cookie goes to the domain itself")
  expect(CookieMatch.sends(domain: ".github.com", path: "/", secure: true, to: URL(string: "http://github.com/favicon.ico")!), false,
         "a Secure cookie never goes over plain http")
  expect(CookieMatch.sends(domain: ".github.com", path: "/org", secure: false, to: URL(string: "https://github.com/organic.ico")!), false,
         "a cookie's path matches on a / boundary")
  expect(CookieMatch.sends(domain: ".github.com", path: "/org", secure: false, to: URL(string: "https://github.com/org/x.ico")!), true,
         "and below it")
}
