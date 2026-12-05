// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "GitHubConnectionKit", platforms: [.iOS(.v15), .macOS(.v12)], products: [.library(name: "GitHubConnectionKit", targets: ["GitHubConnectionKit"])], targets: [.target(name: "GitHubConnectionKit")])
