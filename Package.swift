// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "EmbyWall",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "EmbyWall", path: "Sources/EmbyWall")]
)
