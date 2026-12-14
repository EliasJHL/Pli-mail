// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MailEngine",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "MailEngine", targets: ["MailEngine"]),
        .library(name: "MailStore", targets: ["MailStore"]),
        .library(name: "MailTransport", targets: ["MailTransport"]),
        .library(name: "MailSync", targets: ["MailSync"]),
    ],
    dependencies: [
        // SQLite with migrations, observation and FTS5. Pinned: upgrades are deliberate.
        .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1")
    ],
    targets: [
        // Domain: models, MIME, threading, detection. No dependencies, no I/O.
        .target(name: "MailEngine"),
        // Local database, the single source of truth for the interface.
        .target(name: "MailStore", dependencies: ["MailEngine", .product(name: "GRDB", package: "GRDB.swift")]),
        // Read-only IMAP over Network.framework with system TLS validation.
        .target(name: "MailTransport", dependencies: ["MailEngine"]),
        // Moves mail from transport to store: discovery, initial and incremental sync, recovery.
        .target(name: "MailSync", dependencies: ["MailEngine", "MailStore", "MailTransport"]),
        .testTarget(name: "MailEngineTests", dependencies: ["MailEngine"]),
        .testTarget(name: "MailStoreTests", dependencies: ["MailStore"]),
        .testTarget(name: "MailTransportTests", dependencies: ["MailTransport"]),
        .testTarget(name: "MailSyncTests", dependencies: ["MailSync"]),
    ]
)
