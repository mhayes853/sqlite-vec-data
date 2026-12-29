// swift-tools-version: 6.3

import PackageDescription

let package = Package(
  name: "sqlite-vec-data-benchmarks",
  platforms: [.macOS(.v15)],
  dependencies: [
    .package(name: "sqlite-vec-data", path: ".."),
    .package(url: "https://github.com/ordo-one/benchmark", from: "1.45.0")
  ],
  targets: [
    .executableTarget(
      name: "VectorBenchmarks",
      dependencies: [
        .product(name: "Benchmark", package: "benchmark"),
        .product(name: "StructuredQueriesVectorCore", package: "sqlite-vec-data"),
        .product(name: "StructuredQueriesSQLiteVecCore", package: "sqlite-vec-data"),
        .product(name: "StructuredQueriesTursoVecCore", package: "sqlite-vec-data")
      ],
      path: "VectorBenchmarks",
      plugins: [.plugin(name: "BenchmarkPlugin", package: "benchmark")]
    )
  ]
)
