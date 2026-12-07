// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Giddyup",
    platforms: [.macOS(.v14)],
    targets: [
        // Everything that draws, animates and simulates. No app lifecycle in here,
        // so it can be driven by the real app, the Storyboard tool and the tests alike.
        .target(
            name: "GiddyupKit",
            resources: [
                .copy("Resources/Art"),
                .copy("Resources/Fonts"),
            ]
        ),
        // The menu bar app: a transparent, click-through overlay hosting the stage.
        .executableTarget(
            name: "Giddyup",
            dependencies: ["GiddyupKit"]
        ),
        // Renders scripted scenarios offscreen to PNG contact sheets and GIFs,
        // so animation changes can be reviewed without launching the app.
        .executableTarget(
            name: "Storyboard",
            dependencies: ["GiddyupKit"]
        ),
        .testTarget(
            name: "GiddyupKitTests",
            dependencies: ["GiddyupKit"]
        ),
        // Drives the real overlay window with real mouse events.
        .testTarget(
            name: "GiddyupAppTests",
            dependencies: ["Giddyup", "GiddyupKit"]
        ),
    ]
)
