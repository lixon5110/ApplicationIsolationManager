// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [.library(name: "IsolationCore", targets: ["IsolationCore"])]
var targets: [Target] = [
    .target(name: "IsolationCore", dependencies: [.product(name: "TOMLDecoder", package: "TOMLDecoder")]),
    .testTarget(name: "IsolationCoreTests", dependencies: ["IsolationCore"])
]
#if os(macOS)
products += [
    .executable(name: "IsolationMenu", targets: ["IsolationMenu"]),
    .executable(name: "AccessCanary", targets: ["AccessCanary"])
]
targets += [
    .executableTarget(name: "IsolationMenu", dependencies: ["IsolationCore"]),
    .executableTarget(name: "AccessCanary"),
    .testTarget(name: "IsolationMenuTests", dependencies: ["IsolationMenu", "IsolationCore"])
]
#endif

let package = Package(
    name: "ApplicationIsolationManager",
    platforms: [.macOS("26.0")],
    products: products,
    dependencies: [
        .package(url: "https://github.com/dduan/TOMLDecoder.git", exact: "0.4.5")
    ],
    targets: targets
)
