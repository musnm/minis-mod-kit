// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "ContextWindowKit", platforms: [.iOS(.v15), .macOS(.v12)], products: [.library(name: "ContextWindowKit", targets: ["ContextWindowKit"])], targets: [.target(name: "ContextWindowKit")])
