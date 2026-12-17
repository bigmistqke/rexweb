import Foundation

var failures = 0

func expect<T: Equatable>(_ actual: T, _ wanted: T, _ name: String) {
  if actual == wanted {
    print("ok   \(name)")
  } else {
    failures += 1
    print("FAIL \(name)\n     got:    \(actual)\n     wanted: \(wanted)")
  }
}

linkRouteTests()
stackingTests()
paneLayoutTests()
stripGeometryTests()
tabOpenTests()
rexEventTests()
paneMatchTests()
paneIdentityTests()
paneLabelTests()
tabActionsTests()
cookieImportTests()
cookieMatchTests()
localFileTests()

if failures > 0 {
  print("\(failures) failed")
  exit(1)
}
print("all passed")
