// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "macclean",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "macclean"),
        .testTarget(name: "maccleanTests", dependencies: ["macclean"]),
    ]
)
