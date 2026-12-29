# Vector benchmarks

This standalone [Ordo One Benchmark](https://github.com/ordo-one/benchmark) package measures the
public Swift codecs without a database. Run from the repository root with Swift 6.3 on Linux or
macOS 15+. Fixed-size cases require macOS 26+ on Apple platforms. Intel macOS skips Float16.

```sh
swift package --package-path Benchmarks benchmark list
swift package --package-path Benchmarks benchmark
swift package --package-path Benchmarks benchmark run --filter 'Float32 .*'
```

Each sample batches 1,000 operations. The default output marks per-operation values with `*`.
The suite prepares inputs and checks byte round trips before timing. Encoding starts with a
vector and decoding starts with bytes. Compression, quantization, sparse equality, and hashing
have separate benchmarks.

Vectors have 1,536 components. Sparse inputs contain 192 nonzero values. Turso binary inputs
have 1,537 bits to exercise a partial final byte and padding.

## Compare local changes

Save a baseline before editing the library, then run the comparison after editing it. Keep the
machine, Swift toolchain, inputs, and system load as consistent as possible.

```sh
swift package --package-path Benchmarks --allow-writing-to-package-directory benchmark baseline update before
swift package --package-path Benchmarks benchmark baseline compare before
```

SwiftPM builds the benchmarks in release mode. Local baselines live in
`Benchmarks/.benchmarkBaselines/` and are ignored by Git.

## Reference results

The same suite ran against `785d891` (before) and `d915ec6` (after) on an Intel Core i7-10710U
running x86-64 Linux, Swift 6.3.3, and Benchmark 1.47.1 with allocation tracking enabled.
To reproduce either run, copy the tracked `Benchmarks/` files into that revision.

Values are medians per operation. Other builds were running on the machine, and the original
Float32 codecs exceeded the one-second sampling budget in a single batch. Treat wall times
as approximate and use a fresh local baseline for regression checks.

| Operation | Time before | Time after | Allocations before | Allocations after |
| --- | ---: | ---: | ---: | ---: |
| Float32 encode | 2.86 ms | 696 ns | 3,082 | 1 |
| Float32 decode | 3.21 ms | 1.09 µs | 6,145 | 1 |
| Fixed Float32 decode | 6.08 ms | 8.28 µs | 6,145 | 0 |
| SQLiteVec Int8 encode | 3.18 µs | 183 ns | 1 | 1 |
| Fixed SQLiteVec Int8 encode | 246 µs | 407 ns | 1,537 | 1 |
| Fixed SQLiteVec Int8 decode | 44 µs | 8.60 µs | 1 | 0 |
| Turso sparse compress | 4.19 µs | 3.84 µs | 11 | 14 |
| Turso sparse encode | 169 µs | 171 ns | 592 | 1 |
| Turso sparse decode | 511 µs | 1.23 µs | 773 | 2 |
| Turso sparse equality | 1.16 µs | 784 ns | 2 | 0 |
| Turso sparse hash | 6.08 µs | 1.61 µs | 1 | 0 |
| Turso quantize | 18 µs | 18 µs | 1 | 1 |
| Turso quantized encode | 2.48 µs | 198 ns | 8 | 1 |
| Turso quantized decode | 9.11 µs | 3.69 µs | 11 | 1 |
| Turso binary encode | 2.44 µs | 3.43 µs | 2 | 1 |

### Turso follow-up

Sparse compression now counts nonzero entries before allocating storage. Binary encoding
packs eight components at a time, and decoding writes directly into the output array.
Sparse decoding is unchanged and serves as a control.

These results compare `22e3ebb` and `b67aa55` on the same machine. Each value is the median
of three run medians, with both builds pinned to the same logical CPU and the order reversed
for the second pair. Machine load varied, so compare times within each table.

| Operation | Time before | Time after | Allocations before | Allocations after |
| --- | ---: | ---: | ---: | ---: |
| Turso sparse compress | 3.949 µs | 1.857 µs | 14 | 2 |
| Turso binary encode | 2.601 µs | 490 ns | 1 | 1 |
| Turso binary decode | 2.492 µs | 1.486 µs | 1 | 1 |
| Turso sparse decode | 1.109 µs | 1.084 µs | 2 | 2 |

```sh
swift package --package-path Benchmarks benchmark run \
  --filter 'Turso (sparse compress|sparse decode|binary encode|binary decode)' \
  --time-units nanoseconds
```

### SIMD binary decoding

Both array decoders expand each byte into eight Boolean values with `SIMD8<UInt8>`.
SQLiteVec decodes 1,536 bits. Turso decodes the same bits plus one final bit to exercise
the scalar tail. Fixed-size vectors keep their packed storage and skip this step.

| Operation | Before (`86726ed`) | SIMD (`b99f924`) | Allocations before | Allocations after |
| --- | ---: | ---: | ---: | ---: |
| SQLiteVec binary decode | 4,448 ns | 372 ns | 1 | 1 |
| Turso binary decode | 1,340 ns | 451 ns | 1 | 1 |

Each value is the median of five run medians on the Linux machine above. Both builds
ran on the same logical CPU, alternating which ran first in each pair.

```sh
swift package --package-path Benchmarks benchmark run --filter '.* binary decode' --time-units nanoseconds
```

### Fixed-size vectors, packing, and quantization

These results compare `cb3c4ed` and `d0b5d3f` on the same machine, both running the current suite.
Each value is the median of three run medians. Both builds of an operation ran on the same CPU core,
with the order reversed for the second pair. Allocation counts did not change.

| Operation | Before | After | Speedup |
| --- | ---: | ---: | ---: |
| Fixed binary pack | 53,477 ns | 234 ns | 229x |
| Fixed binary quantize | 49,840 ns | 690 ns | 72x |
| Fixed Turso quantized decode | 8,839 ns | 455 ns | 19x |
| Fixed Float32 equality | 4,114 ns | 242 ns | 17x |
| Turso quantized decode | 1,783 ns | 163 ns | 11x |
| Fixed binary Hamming distance | 231 ns | 22 ns | 11x |
| Turso quantize | 10,658 ns | 1,521 ns | 7.0x |
| Fixed SQLiteVec Int8 decode | 2,335 ns | 338 ns | 6.9x |
| Turso dequantize | 1,867 ns | 324 ns | 5.8x |
| SQLiteVec binary encode | 940 ns | 222 ns | 4.2x |
| Turso sparse decode | 969 ns | 282 ns | 3.4x |
| Turso sparse equality | 330 ns | 101 ns | 3.3x |
| Fixed Float32 decode | 2,288 ns | 722 ns | 3.2x |
| Fixed Float32 hash | 14,172 ns | 5,210 ns | 2.7x |
| Turso sparse hash | 1,359 ns | 684 ns | 2.0x |
| Turso binary encode | 372 ns | 230 ns | 1.6x |

Turso sparse compression (1,332 ns before, 1,497 ns after) and Float32 decoding (282 ns before,
302 ns after) served as controls. Their library code compiles to the same instructions in both
builds, so treat differences of up to about 12% as code placement rather than a change in the
library.
