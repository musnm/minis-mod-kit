// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "HostAccessKit", platforms: [.iOS(.v15), .macOS(.v12)], products: [.library(name: "HostAccessKit", targets: ["HostAccessKit"])], targets: [.target(name: "HostAccessKit")])
