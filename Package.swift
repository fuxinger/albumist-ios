// swift-tools-version: 6.0
// Albumist – platform-independent core.
// The iOS app (App/) links these libraries. Everything in here builds and tests on
// macOS, iOS and Linux so the business logic is verifiable without a Mac.
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "AlbumistKit",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [
        .library(name: "AlbumistCore", targets: ["AlbumistCore"]),
        .library(name: "AlbumistStore", targets: ["AlbumistStore"]),
        .library(name: "AlbumistWorldMap", targets: ["AlbumistWorldMap"]),
        .library(name: "AlbumistEngine", targets: ["AlbumistEngine"]),
        .library(name: "AlbumistMap", targets: ["AlbumistMap"]),
        .library(name: "AlbumistSunWidget", targets: ["AlbumistSunWidget"]),
        .library(name: "AlbumistTestSupport", targets: ["AlbumistTestSupport"]),
    ],
    targets: [
        // Apple platforms ship SQLite as the `SQLite3` module; Linux needs a module map.
        .systemLibrary(
            name: "CSQLite",
            path: "Sources/CSQLite",
            providers: [.apt(["libsqlite3-dev"])]
        ),
        .target(
            name: "AlbumistCore",
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlbumistStore",
            dependencies: [
                "AlbumistCore",
                .target(name: "CSQLite", condition: .when(platforms: [.linux])),
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlbumistWorldMap",
            dependencies: ["AlbumistCore"],
            resources: [.copy("Resources/world.albumistmap"), .copy("Resources/LICENSE-NaturalEarth.txt")],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AlbumistEngine",
            dependencies: ["AlbumistCore", "AlbumistStore", "AlbumistMap"],
            swiftSettings: strictSettings
        ),
        // "Deine Welt" (map concept 2.0, approved 20.11.2026): the map summary, its numbers and
        // the data of the share images. Its own module, so the map builds and tests on its own.
        .target(
            name: "AlbumistMap",
            dependencies: ["AlbumistCore", "AlbumistSunWidget"],
            swiftSettings: strictSettings
        ),
        // What the app prepares for its sun widget and what the widget makes of it (A254, E30-203): the one part both programs link, so
        // it needs nothing but Foundation.
        .target(name: "AlbumistSunWidget", swiftSettings: strictSettings),
        .target(
            name: "AlbumistTestSupport",
            dependencies: ["AlbumistCore"],
            swiftSettings: strictSettings
        ),
        // Files of the UI tests built here as well so Linux tests them: test12's pause check,
        // which app process the end of the app is about (UITestLaunchRecord), the accessibility
        // test's check of text running off the side (SideShelfCheck), the app's lifecycle lines
        // next to a Home press (UITestLifecycle), which launches keep the animations (UITestMotion),
        // and how the waits look for an element (UITestPolling).
        .target(
            name: "AlbumistUITestLogic",
            path: "App/AlbumistUITests",
            sources: ["PauseCountCheck.swift", "UITestLaunchRecord.swift", "SideShelfCheck.swift", "UITestLifecycle.swift", "UITestMotion.swift",
                      "UITestPolling.swift", "ReachPlan.swift", "PictureContrast.swift",
                      "PictureWords.swift"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlbumistUITestLogicTests",
            dependencies: ["AlbumistUITestLogic"],
            swiftSettings: strictSettings
        ),
        // The simulator's demo library as a plan (rebuild stage S4): the same file the app's
        // `DemoLibrary.seed` writes from, so Linux compares the UI tests' fixed analysis results
        // (`DemoAnalysis`) with what the seed writes.
        .target(
            name: "AlbumistDemoPlan",
            dependencies: ["AlbumistCore"],
            path: "App/Albumist/Platform",
            sources: ["DemoLibraryPlan.swift"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlbumistDemoPlanTests",
            dependencies: ["AlbumistDemoPlan", "AlbumistCore"],
            swiftSettings: strictSettings
        ),
        // The big self-test of Fuchs' own builds (A226, A228): what it checks and what its report holds, built here as well so Linux
        // tests it. The app compiles the same files itself, and only with the condition `ALBUMIST_OWNER` (`App/project.yml`).
        .target(
            name: "AlbumistOwnerCheck",
            dependencies: ["AlbumistCore", "AlbumistEngine", "AlbumistStore", "AlbumistMap"],
            path: "App/Albumist/OwnerCheck/Core",
            swiftSettings: strictSettings + [.define("ALBUMIST_OWNER")]
        ),
        .testTarget(
            name: "AlbumistOwnerCheckTests",
            dependencies: ["AlbumistOwnerCheck", "AlbumistCore", "AlbumistEngine", "AlbumistStore", "AlbumistMap", "AlbumistSunWidget", "AlbumistWorldMap",
                           "AlbumistTestSupport"],
            swiftSettings: strictSettings
        ),
        // The own world under the sample film (A244), only in Fuchs' own builds: its clock, its file, its words with the page, built here
        // as well so Linux tests them.
        .target(
            name: "AlbumistOwnWorld",
            dependencies: ["AlbumistCore", "AlbumistMap"],
            path: "App/Albumist/OwnWorld/Core",
            swiftSettings: strictSettings + [.define("ALBUMIST_OWNER")]
        ),
        // „Eine Reise durch deine Reisen“ (A299), only in Fuchs' own builds: the silk thread's way, its fibres and what the graphics chip gets,
        // built here as well so Linux tests them. Its tests run with the own world's, the other part only his builds have.
        .target(
            name: "AlbumistVoyage",
            dependencies: ["AlbumistCore"],
            path: "App/Albumist/Voyage/Core",
            swiftSettings: strictSettings + [.define("ALBUMIST_OWNER")]
        ),
        .testTarget(
            name: "AlbumistOwnWorldTests",
            dependencies: ["AlbumistOwnWorld", "AlbumistVoyage", "AlbumistCore", "AlbumistMap", "AlbumistTestSupport"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlbumistCoreTests",
            dependencies: ["AlbumistCore", "AlbumistWorldMap", "AlbumistTestSupport"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlbumistMapTests",
            dependencies: ["AlbumistMap", "AlbumistCore", "AlbumistSunWidget", "AlbumistWorldMap", "AlbumistTestSupport"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlbumistStoreTests",
            dependencies: ["AlbumistStore", "AlbumistCore", "AlbumistTestSupport"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AlbumistEngineTests",
            dependencies: ["AlbumistEngine", "AlbumistStore", "AlbumistCore", "AlbumistWorldMap", "AlbumistTestSupport", "AlbumistDemoPlan",
                           "AlbumistMap", "AlbumistOwnerCheck"],
            // Files written by earlier TestFlight builds (`UpdateFromEarlierBuildsTests`, README there).
            resources: [.copy("Fixtures")],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
