// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "PersonaInjectionKit", platforms: [.iOS(.15), .macOS(.12)], products: [.library(name: "PersonaInjectionKit", targets: [.target(name: "PersonaInjectionKit")])], targets: [.target(name: "PersonaInjectionKit")])
