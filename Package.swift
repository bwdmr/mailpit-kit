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
    
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", from: "1.12.2"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.12.0"),
        .package(url: "https://github.com/swift-server/swift-openapi-async-http-client", from: "1.5.0"),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.6.0")
    ],
    
    targets: [
        .target(
            name: "MailpitKit",
            dependencies: [
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIAsyncHTTPClient", package: "swift-openapi-async-http-client")
            ],
            exclude: [
                "openapi.json",
            ],
            resources: [
                .copy("openapi.json"),
                .copy("openapi-generator-config.yaml")
            ]
        ),
        
        .testTarget(
                name: "MailpitKitTests",
                dependencies: [
                    "MailpitKit",
                    .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                ]
            ),
        .testTarget(
            name: "MailpitKitIntegrationTests",
            dependencies: [
                "MailpitKit",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIAsyncHTTPClient", package: "swift-openapi-async-http-client"),
            ]
        ),
    ],
    
    swiftLanguageModes: [.v6]
)
