// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "TerminalFeatureKit", platforms: [.iOS(.v15), .macOS(.v12)], products: [.library(name: "TerminalFeatureKit", targets: ["TerminalFeatureKit"])], targets: [.target(name: "TerminalFeatureKit")])
