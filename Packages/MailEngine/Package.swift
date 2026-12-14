// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MailEngine",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "MailEngine", targets: ["MailEngine"])
    ],
    targets: [
        .target(name: "MailEngine"),
        .testTarget(name: "MailEngineTests", dependencies: ["MailEngine"]),
    ]
)
