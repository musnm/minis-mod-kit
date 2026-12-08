// swift-tools-version: 5.9
import PackageDescription
let package = Package(name:"PersonaInjectionKit",platforms:[.iOS(.v16),.macOS(.v13)],products:[.library(name:"PersonaInjectionKit",targets:["PersonaInjectionKit"])],targets:[.target(name:"PersonaInjectionKit",path:".",exclude:["Tests","README.md","evidence.md"],sources:["PersonaEngine.swift","PersonaViews.swift"]),.testTarget(name:"PersonaInjectionKitTests",dependencies:["PersonaInjectionKit"],path:"Tests")])
