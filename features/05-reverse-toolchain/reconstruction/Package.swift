// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "ReverseAnalysisKit", platforms: [.iOS(.v15), .macOS(.v12)], products: [.library(name: "ReverseAnalysisKit", targets: ["ReverseAnalysisKit"])], targets: [.target(name: "ReverseAnalysisKit")])
