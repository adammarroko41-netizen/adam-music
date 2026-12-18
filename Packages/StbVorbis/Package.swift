// swift-tools-version:5.9
import PackageDescription

/// stb_vorbis v1.25 (public domain, https://github.com/nothings/stb): decodes Ogg Vorbis, which iOS cannot.
/// stb_vorbis.c is unchanged; include/stb_vorbis.h is its header part (lines 1–450).
let package = Package(
    name: "StbVorbis",
    platforms: [.iOS(.v17)],
    products: [.library(name: "StbVorbis", targets: ["StbVorbis"])],
    targets: [.target(name: "StbVorbis")]
)
