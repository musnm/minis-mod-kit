// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "PersonaInjectionKit",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "PersonaInjectionKit", targets: ["PersonaInjectionKit"])],
    targets: [.target(name: "PersonaInjectionKit", path: ".", sources: ["PersonaEngine.swift", "PersonaViews.swift"])]
)
