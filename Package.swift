// swift-tools-version: 6.3;(experimentalCGen)
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "sqlite-vec-data",
  platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v16), .watchOS(.v9)],
  products: [
    .library(name: "SQLiteVecData", targets: ["SQLiteVecData"]),
    .library(name: "CSQLiteVec", targets: ["CSQLiteVec"]),
    .library(name: "StructuredQueriesSQLiteVecCore", targets: ["StructuredQueriesSQLiteVecCore"]),
    .library(name: "StructuredQueriesTursoVecCore", targets: ["StructuredQueriesTursoVecCore"]),
    .library(name: "StructuredQueriesVectorCore", targets: ["StructuredQueriesVectorCore"]),
    .library(name: "SQLiteVecDataTestSupport", targets: ["SQLiteVecDataTestSupport"])
  ],
  traits: [
    .default(enabledTraits: ["SQLiteVecNEON", "SQLiteVecAVX"]),
    .trait(
      name: "SQLiteVecNEON",
      description: "Enable sqlite-vec NEON vector implementations on 64-bit ARM."
    ),
    .trait(
      name: "SQLiteVecAVX",
      description: "Enable sqlite-vec AVX vector implementations on AVX-capable x86 processors."
    ),
    .trait(
      name: "SQLiteVecStaticAPI",
      description: "Has no effect. Kept so that existing manifests still resolve."
    )
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-docc-plugin", from: "1.0.0"),
    .package(url: "https://github.com/pointfreeco/swift-tagged", from: "0.10.0"),
    .package(
      url: "https://github.com/pointfreeco/swift-structured-queries",
      from: "0.35.0",
      traits: ["Tagged"]
    ),
    .package(
      url: "https://github.com/pointfreeco/sqlite-data",
      from: "1.9.0",
      traits: ["Tagged"]
    ),
    .package(url: "https://github.com/pointfreeco/xctest-dynamic-overlay", from: "1.4.3")
  ],
  targets: [
    .target(
      name: "CSQLiteVec",
      exclude: ["sqlite-vec.c", "SHA256SUMS", "LICENSE-MIT"],
      cSettings: [
        .headerSearchPath("."),
        .define("SQLITE_VEC_ENABLE_NEON", to: "1", .when(traits: ["SQLiteVecNEON"])),
        .define("SQLITE_VEC_ENABLE_AVX", to: "1", .when(traits: ["SQLiteVecAVX"]))
      ],
      linkerSettings: [.linkedLibrary("m", .when(platforms: [.linux]))],
      plugins: [.plugin(name: "PatchSQLiteVec")]
    ),
    .target(name: "CSQLiteVecLinked", dependencies: ["CSQLiteVec"]),
    .target(
      name: "StructuredQueriesVectorCore",
      dependencies: [
        .product(name: "StructuredQueriesCore", package: "swift-structured-queries")
      ]
    ),
    .target(
      name: "StructuredQueriesSQLiteVecCore",
      dependencies: [
        "StructuredQueriesVectorCore",
        .product(name: "StructuredQueriesSQLiteCore", package: "swift-structured-queries")
      ]
    ),
    .target(
      name: "StructuredQueriesTursoVecCore",
      dependencies: [
        "StructuredQueriesVectorCore",
        .product(name: "StructuredQueriesSQLiteCore", package: "swift-structured-queries")
      ]
    ),
    .target(
      name: "SQLiteVecData",
      dependencies: [
        "CSQLiteVecLinked",
        "StructuredQueriesSQLiteVecCore",
        .product(name: "SQLiteData", package: "sqlite-data")
      ]
    ),
    .target(
      name: "SQLiteVecDataTestSupport",
      dependencies: [
        "SQLiteVecData"
      ]
    ),
    .testTarget(
      name: "StructuredQueriesVectorCoreTests",
      dependencies: [
        "StructuredQueriesVectorCore",
        .product(name: "StructuredQueriesTestSupport", package: "swift-structured-queries")
      ]
    ),
    .testTarget(
      name: "StructuredQueriesTursoVecCoreTests",
      dependencies: [
        "StructuredQueriesTursoVecCore",
        "StructuredQueriesSQLiteVecCore",
        .product(name: "StructuredQueriesSQLite", package: "swift-structured-queries"),
        .product(name: "StructuredQueriesTestSupport", package: "swift-structured-queries")
      ]
    ),
    .testTarget(
      name: "SQLiteVecDataTests",
      dependencies: [
        "SQLiteVecData",
        "SQLiteVecDataTestSupport",
        .product(name: "StructuredQueriesTestSupport", package: "swift-structured-queries"),
        .product(name: "IssueReportingTestSupport", package: "xctest-dynamic-overlay")
      ],
      swiftSettings: [
        .define("SQLITE_VEC_AVX_ENABLED", .when(traits: ["SQLiteVecAVX"]))
      ]
    ),
    .plugin(name: "PatchSQLiteVec", capability: .buildTool())
  ]
)
