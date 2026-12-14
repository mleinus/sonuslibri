// swift-tools-version: 6.2
import PackageDescription

// The layout (docs/plugins/README.md):
//   AudiobookCore     the books, planning, library, plugin API: Foundation only
//   CDPlugins, CataloguePlugins, FinnishPlugins, ServerPlugins, ExamplePlugins   portable plugins: Core only
//   AudiobookEngine   the library, the work on it and a person's actions, for every front end: portable
//   PlatformTools     the platform layer for systems without Apple's frameworks: never in the Mac app
//   SonusLibriServer  the engine behind an HTTP API (Hummingbird; not built on the Mac)
//   sonuslibri        the program for Linux (not built on the Mac)
//   CoreTests         checks of the portable part (`make test-linux`)
//   EngineTests       the engine driven as a front end would, on stand-in subsystems
// and on the Mac:
//   PlatformMac       Core's audio engine on the Mac (AVFoundation)
//   whisper           whisper.cpp, as its makers build it for Apple's systems (Whisper models)
//   MacPlugins        plugins that need the Mac (CDs, Books, Music, speech)
//   SonusLibri        the Mac app: windows and Settings, and the list of plugins
// Elsewhere (Linux, Windows) only the portable part is in the package.
let swift6: [SwiftSetting] = [.swiftLanguageMode(.v6)]

var products: [Product] = [
    // What a port to Linux or Windows builds on.
    .library(name: "AudiobookCore", targets: ["AudiobookCore"]),
    .library(name: "AudiobookEngine", targets: ["AudiobookEngine"]),
    .library(name: "PortablePlugins", targets: ["CDPlugins", "CataloguePlugins", "FinnishPlugins", "ServerPlugins", "ExamplePlugins"])
]

var targets: [Target] = [
    .target(name: "AudiobookCore", path: "Sources/AudiobookCore", swiftSettings: swift6),
    // Built-in plugins, a module per group.
    .target(name: "CDPlugins", dependencies: ["AudiobookCore"], path: "Sources/Plugins/CD", swiftSettings: swift6),
    .target(name: "CataloguePlugins", dependencies: ["AudiobookCore"], path: "Sources/Plugins/Catalogues", swiftSettings: swift6),
    // Finnish libraries (Finna) and bookshop (Suomalainen Kirjakauppa): a regional add-on.
    .target(name: "FinnishPlugins", dependencies: ["AudiobookCore"], path: "Sources/Plugins/Finnish", swiftSettings: swift6),
    // Copying finished audiobooks to Audiobookshelf, Plex or Jellyfin.
    .target(name: "ServerPlugins", dependencies: ["AudiobookCore"], path: "Sources/Plugins/Servers", swiftSettings: swift6),
    // Example plugins for docs/plugins/: built and tested with the package, not in the app.
    .target(name: "ExamplePlugins", dependencies: ["AudiobookCore"], path: "Sources/Plugins/Examples", swiftSettings: swift6),
    // What a system without Apple's frameworks uses in their place, in plain Swift or by
    // running tools (FFmpeg). It builds everywhere so it is tested everywhere, but the Mac
    // app does not depend on it: nothing here is ever inside the Mac app.
    .target(name: "PlatformTools", dependencies: ["AudiobookCore", "CDPlugins"], path: "Sources/PlatformTools", swiftSettings: swift6),
    // The engine: the library, the work on it and the actions a person takes, written once for
    // every front end (the Mac app's windows, the web interface). Portable: Core, the portable
    // plugins and Swift's own modules only (`make check-engine`).
    .target(
        name: "AudiobookEngine",
        dependencies: ["AudiobookCore", "CDPlugins", "CataloguePlugins", "FinnishPlugins", "ServerPlugins"],
        path: "Sources/AudiobookEngine",
        swiftSettings: swift6 + [.defaultIsolation(MainActor.self)]
    ),
    // What a program needs to use another computer's SonusLibri server: the Mac app imports
    // CDs with a server's drive through it. Foundation only.
    .target(name: "ServerClient", dependencies: ["AudiobookCore"], path: "Sources/ServerClient", swiftSettings: swift6),
    .testTarget(
        name: "EngineTests",
        dependencies: ["AudiobookEngine", "AudiobookCore", "PlatformTools", "CDPlugins", "CataloguePlugins", "FinnishPlugins", "ServerPlugins", "ServerClient"],
        path: "Tests/EngineTests",
        swiftSettings: swift6
    ),
    // The tools other systems use (FFmpeg, the drive, speech), run for real where they are installed.
    .testTarget(
        name: "ToolsTests",
        dependencies: ["PlatformTools", "AudiobookEngine", "AudiobookCore", "CDPlugins"],
        path: "Tests/ToolsTests",
        swiftSettings: swift6
    ),
    .testTarget(
        name: "CoreTests",
        dependencies: ["AudiobookCore", "CDPlugins", "CataloguePlugins", "FinnishPlugins", "ServerPlugins", "ExamplePlugins", "PlatformTools"],
        path: "Tests/CoreTests",
        swiftSettings: swift6
    )
]

#if os(macOS)
products.insert(.executable(name: "SonusLibri", targets: ["SonusLibri"]), at: 0)
targets += [
    .target(name: "PlatformMac", dependencies: ["AudiobookCore"], path: "Sources/PlatformMac", swiftSettings: swift6),
    // Whisper speech models heard on this Mac (Settings → AI Models). The same whisper.cpp
    // release as the Linux image's whisper-cli (v1.9.6); `make app` puts it in the app.
    .binaryTarget(name: "whisper",
                  url: "https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-b5907-xcframework.zip",
                  checksum: "2482ad38f3c8f25a0521d284c9ad3e5838aaa812f57c936f32624b9b7b1bc36c"),
    .target(name: "MacPlugins", dependencies: ["AudiobookCore", "CDPlugins", "PlatformMac", "whisper"], path: "Sources/Plugins/Mac", swiftSettings: swift6),
    .executableTarget(
        name: "SonusLibri",
        dependencies: ["AudiobookCore", "AudiobookEngine", "PlatformMac", "CDPlugins", "CataloguePlugins", "FinnishPlugins", "ServerPlugins", "MacPlugins", "ServerClient"],
        path: "Sources/SonusLibri",
        swiftSettings: swift6 + [.defaultIsolation(MainActor.self)],
        linkerSettings: [
            // Embeds Info.plist so the bare executable has a bundle id and the
            // Apple Events usage text needed to read the Music app's selection.
            .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                          "-Xlinker", "__info_plist", "-Xlinker", "Resources/Info.plist",
                          // whisper.framework is in the app's Frameworks folder.
                          "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
        ]
    )
]
#endif

// Packages from elsewhere: only what the server needs, and only where it is built. The Mac
// app uses none (whisper.cpp above is a finished framework, not a package). Their versions
// are kept in linux/Package.resolved (`make lock-linux`).
var dependencies: [Package.Dependency] = []

#if !os(macOS)
dependencies.append(.package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"))
// Hummingbird brings this one along; it is named so the server can hear the stop signal itself.
dependencies.append(.package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.0.0"))
// The engine behind an HTTP API with live updates: what the web interface talks to.
targets.append(.target(
    name: "SonusLibriServer",
    dependencies: ["AudiobookCore", "AudiobookEngine", "PlatformTools", "CDPlugins", "ServerPlugins", .product(name: "Hummingbird", package: "hummingbird"),
                   .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                   .product(name: "UnixSignals", package: "swift-service-lifecycle")],
    path: "Sources/SonusLibriServer",
    swiftSettings: swift6
))
// The server's tests sit with the engine's, on the same stand-in subsystems.
if let tests = targets.first(where: { $0.name == "EngineTests" }) {
    tests.dependencies += ["SonusLibriServer", .product(name: "Hummingbird", package: "hummingbird"),
                           .product(name: "HummingbirdTesting", package: "hummingbird")]
}
#endif

#if !os(macOS)
// The program for systems without Apple's frameworks: the engine on FFmpeg, the drive's own
// commands and the speech plugins, driven from the command line (and, from Stage 3, serving
// the web interface). The Mac has its app instead.
products.append(.executable(name: "sonuslibri", targets: ["sonuslibri"]))
targets.append(.executableTarget(
    name: "sonuslibri",
    dependencies: ["AudiobookCore", "AudiobookEngine", "PlatformTools", "SonusLibriServer", "CDPlugins", "CataloguePlugins", "FinnishPlugins", "ServerPlugins"],
    // Not "Sources/sonuslibri": on a Mac that is the same folder as the app's Sources/SonusLibri.
    path: "Sources/LinuxProgram",
    swiftSettings: swift6 + [.defaultIsolation(MainActor.self)]
))
#endif

let package = Package(
    name: "SonusLibri",
    platforms: [.macOS(.v26)],
    products: products,
    dependencies: dependencies,
    targets: targets
)
