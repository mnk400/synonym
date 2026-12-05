// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Synonym",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "SynonymKit"),
        .executableTarget(
            name: "Synonym",
            dependencies: ["SynonymKit"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "SynonymKitTests", dependencies: ["SynonymKit"]),
    ]
)
