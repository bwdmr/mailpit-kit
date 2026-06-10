// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "mailpit-kit",
    platforms: [
        .macOS(.v10_15),
        .iOS(.v13),
        .watchOS(.v6),
        .tvOS(.v13),
    ],
    products: [
        .library(name: "MailpitKit", targets: ["MailpitKit"]),
    ],
    targets: [
        .target(
            name: "MailpitKit"
        ),
        .testTarget(
            name: "MailpitKitTests",
            dependencies: ["MailpitKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
