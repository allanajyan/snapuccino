// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Snapuccino", platforms: [.macOS("15.0")], products: [.executable(name: "Snapuccino", targets: ["Snapuccino"])], targets: [.executableTarget(name: "Snapuccino")])
