// swift-tools-version: 6.2
import PackageDescription

// Platform-independent core of the iOS client: API access, exact money
// arithmetic, months and the read-only response cache. No UI, no third-party
// dependencies, so `swift test` runs on a plain macOS host.
let package = Package(
  name: "CapitalKit",
  platforms: [.iOS("26.0"), .macOS("26.0")],
  products: [.library(name: "CapitalKit", targets: ["CapitalKit"])],
  targets: [
    .target(name: "CapitalKit"),
    .testTarget(name: "CapitalKitTests", dependencies: ["CapitalKit"]),
  ]
)
