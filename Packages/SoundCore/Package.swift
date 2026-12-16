// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SoundCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "SoundCore", targets: ["SoundCore"])],
    targets: [
        // LAME 3.100 under LGPL (see Sources/CLAME/COPYING); only the encoder is built.
        .target(
            name: "CLAME",
            exclude: ["COPYING"],
            cSettings: [
                .define("HAVE_CONFIG_H"),
                .headerSearchPath("."),
                // -O2 even in Debug: unoptimised LAME encodes 3.5x slower, and Release's -Os is 12% slower than -O2.
                .unsafeFlags(["-w", "-O2"])
            ]
        ),
        .target(name: "SoundCore", dependencies: ["CLAME"]),
        .testTarget(name: "SoundCoreTests", dependencies: ["SoundCore"]),
    ]
)
