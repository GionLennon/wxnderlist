// swift-tools-version:5.9
// automerge-swift 0.7.2 (aa45d17ac92c), vendored for Linux only (docs/linux.md). The Mac and
// iPhone use the upstream package. Changes from upstream: no XCFramework (Linux links the Rust
// core that bin/linux builds with cargo, libuniffi_automerge.a), and no _AutomergeLinux.swift
// (an #error that only says Linux isn't offered as a download).
import PackageDescription

let package = Package(
    name: "Automerge",
    products: [
        .library(name: "Automerge", targets: ["Automerge", "AutomergeUtilities"]),
    ],
    targets: [
        .systemLibrary(name: "_CAutomergeUniffi"),
        .target(name: "AutomergeUniffi", dependencies: ["_CAutomergeUniffi"], path: "./AutomergeUniffi"),
        .target(name: "Automerge", dependencies: ["AutomergeUniffi"]),
        .target(name: "AutomergeUtilities", dependencies: ["Automerge"]),
    ]
)
