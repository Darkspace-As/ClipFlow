// swift-tools-version: 6.0
import PackageDescription

var packages: [Package.Dependency] = [
    .package(url: "https://github.com/scinfu/SwiftSoup.git", exact: "2.15.1"),
    .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21")
]
var core: [Target.Dependency] = ["Intake", "SwiftSoup", "ZIPFoundation"]
#if os(Linux)
packages.append(.package(url: "https://github.com/apple/swift-crypto.git", exact: "3.12.3"))
core.append(.product(name: "Crypto", package: "swift-crypto"))
#endif

let package = Package(
    name: "ClipFlowKit", platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ClipCore", targets: ["ClipCore"]), .library(name: "Intake", targets: ["Intake"])],
    dependencies: packages,
    targets: [
        .target(name: "Intake"),
        .target(name: "ClipCore", dependencies: core),
        .testTarget(name: "CoreTests", dependencies: ["ClipCore", "Intake"])
    ], swiftLanguageModes: [.v5]
)
