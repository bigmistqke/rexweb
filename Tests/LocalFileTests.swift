import Foundation

func localFileTests() {
  expect(LocalFile.readAccess(for: URL(fileURLWithPath: "/Users/me/Downloads/page.html")), URL(fileURLWithPath: "/Users/me/Downloads/", isDirectory: true),
         "a local page can read its own folder, not all of /")
}
