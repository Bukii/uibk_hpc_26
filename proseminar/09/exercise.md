# Assignment 09

## Exercise 1

### Try to use auto-vectorization in the compiler. Which flag(s)? Limit the change to enabling vectorization only

`-ftree-vectorize` on top of `-O1` (target `vecmadd_vec`) enables only the loop vectorizer, none of the other `-O2`/`-O3` optimizations. `-fopt-info-vec` confirms it:

```
vecmadd.c:56:27: optimized: loop vectorized using 16 byte vectors
```

16-byte vectors are SSE (4 floats per instruction), the x86-64 baseline; AVX would need `-march`/`-mavx`

### Measure the execution time for the same problem sizes and compute the speedups

LCC3, gcc 12.2.0, plain `malloc`, 1e6 repetitions (all runs verified `OK`):

| size   | seq [s] | vectorized [s] | speedup |
|-------:|--------:|---------------:|--------:|
|    256 |   0.338 |          0.064 |    5.3x |
|    512 |   0.674 |          0.132 |    5.1x |
|   1024 |   1.342 |          0.258 |    5.2x |
|   2048 |   2.682 |          0.510 |    5.3x |
|   4096 |   5.367 |          1.598 |    3.4x |
|   8192 |  10.727 |          3.242 |    3.3x |
|  16384 |  21.474 |          6.570 |    3.3x |
|  65536 |  86.608 |         36.257 |    2.4x |
| 131072 | 173.268 |         72.573 |    2.4x |

### What can you observe in terms of performance? Is the result still correct?

- Yes, still correct: every element equals the expected `500000.0` (the constants keep all values exactly representable in `float`)
- Vectorization is always faster
- For small sizes the speedup is ~5.2x, more than the SIMD width of 4, so the 4x fewer FP instructions (see `perf`) are not the only effect:
    - the scalar `-O1` code likely also has more overhead per element (loads, stores, loop control)

### Does varying the problem size affect the performance gain or loss?

Yes, the speedup drops in steps that match the cache sizes (LCC3: 32 KiB L1, 256 KiB L2):

- up to 2048 (24 KiB, fits in L1): ~5.2x
- 4096 to 16384 (48 to 192 KiB, fits in L2): ~3.3x
- 65536 and above (768 KiB+): ~2.4x

### Use `perf` to investigate the origin of the performance difference. Which events are suitable?

`perf stat -e rUUEE` takes the umask first, then the event code (e.g. `r1010`). LCC3, size 2048, 1e6 repetitions:

| Event | Code | seq | vectorized |
|---|---|---:|---:|
| `FP_COMP_OPS_EXE.X87` | `r0110` | 3,741 | 1,101 |
| `FP_COMP_OPS_EXE.MMX` | `r0210` | 0 | 0 |
| `FP_COMP_OPS_EXE.SSE_FP` | `r0410` | 4,096,032,322 | 1,024,012,940 |
| `FP_COMP_OPS_EXE.SSE_FP_PACKED` | `r1010` | 0 | 1,024,015,149 |
| `FP_COMP_OPS_EXE.SSE_FP_SCALAR` | `r2010` | 4,096,031,532 | 2,067 |
| `FP_COMP_OPS_EXE.SSE_SINGLE_PRECISION` | `r4010` | 4,096,622,196 | 1,024,010,425 |
| `FP_COMP_OPS_EXE.SSE_DOUBLE_PRECISION` | `r8010` | 2,069 | 2,067 |

Suitable: `SSE_FP_PACKED` and `SSE_FP_SCALAR` show whether vector or scalar instructions run, `SSE_SINGLE_PRECISION` confirms `float` work. `SSE_FP` is only the total. `X87`, `MMX` and `SSE_DOUBLE_PRECISION` are ~0 (start-up noise) and serve as a sanity check.

There are 2048 x 1e6 = 2.048e9 elements with 2 FP operations each. The baseline runs 4.096e9 scalar ops, the vectorized build 1.024e9 packed ops and practically no scalar ones: exactly 4x fewer FP instructions, which explains most of the speedup.

### Effect of memory alignment

`./vecmadd_vec <size> <alignment>`: `0` uses plain `malloc`, any other value `aligned_alloc`. The program prints the address of each vector modulo 64.

The requested alignment is only a minimum. LCC3, 1e6 repetitions, one run each, times in seconds (all runs `OK`):

| alignment | `a,b,c` mod 64 | seq 2048 | seq 4096 | seq 16384 | vec 2048 | vec 4096 | vec 16384 |
|---|---|---:|---:|---:|---:|---:|---:|
| 0 (`malloc`) | 32,48,0 | 2.687 | 5.371 | 21.480 | 0.511 | 1.599 | 6.492 |
| 2  | 32,48,0 | 2.691 | 5.378 | 21.515 | 0.511 | 1.596 | 6.611 |
| 4  | 32,48,0 | 2.695 | 5.384 | 21.494 | 0.512 | 1.594 | 6.726 |
| 8  | 32,48,0 | 2.687 | 5.379 | 21.467 | 0.510 | 1.595 | 6.544 |
| 16 | 32,48,0 | 2.690 | 5.389 | 21.546 | 0.510 | 1.615 | 6.488 |
| 32 | 0,32,0  | 2.688 | 5.384 | 21.476 | 0.510 | 1.771 | 7.092 |
| 64 | 0,0,0   | 2.687 | 5.381 | 21.488 | 0.510 | 1.811 | 7.215 |

- `0` to `16` give the same addresses: `malloc` already returns 16-byte aligned memory, which is all SSE needs. Their differences (up to 4 % at 16384) are run-to-run variation.
- The sequential version does not depend on the alignment, and neither does the vectorized one at 2048.
- At 4096 and 16384 the vectorized version is **slower** with 32 and 64 byte alignment (roughly 9 to 13 % compared to `malloc`). Larger alignment also changes where the vectors lie relative to each other; address conflicts between them (e.g. 4K aliasing) are a possible cause

## Exercise 2

Compiled with `-fopenmp-simd`, which enables only the `simd` directives

### Compile with `-O1` but without auto-vectorization flags and compare the performance for the problem sizes to the sequential and compiler-vectorized versions. What can you observe? Is the result still correct?

`gcc -O1 -fopenmp-simd`. `-fopt-info-vec` shows the loop is vectorized with 16-byte vectors without `-ftree-vectorize`.

All problem sizes, LCC3, 1e6 repetitions, plain `malloc` (speedup over sequential in brackets):

| size | seq [s] | auto-vec [s] | OpenMP simd [s] |
|---:|---:|---:|---:|
| 256 | 0.340 | 0.064 (5.3x) | 0.065 (5.2x) |
| 512 | 0.672 | 0.132 (5.1x) | 0.133 (5.1x) |
| 1024 | 1.342 | 0.258 (5.2x) | 0.258 (5.2x) |
| 2048 | 2.683 | 0.509 (5.3x) | 0.510 (5.3x) |
| 4096 | 5.367 | 1.593 (3.4x) | 1.590 (3.4x) |
| 8192 | 10.728 | 3.231 (3.3x) | 3.234 (3.3x) |
| 16384 | 21.481 | 6.488 (3.3x) | 6.606 (3.3x) |
| 65536 | 86.675 | 36.462 (2.4x) | 36.447 (2.4x) |
| 131072 | 173.463 | 72.982 (2.4x) | 72.940 (2.4x) |

OpenMP simd performs like the auto-vectorized version at every size, with the same drops at the L1 and L2 boundaries. The result is still correct.

Size 2048 in detail:

| version (float, size 2048)             | time [s] | speedup vs seq |
|----------------------------------------|---------:|---------------:|
| sequential `-O1`                       |    2.683 |           1.0x |
| auto-vectorized `-O1 -ftree-vectorize` |    0.510 |           5.3x |
| OpenMP simd `-O1 -fopenmp-simd`        |    0.510 |           5.3x |

### Verify any findings using `perf` as described in Exercise 1

LCC3, size 2048, 1e6 repetitions (`float` binaries):

| Event | Code | seq | OpenMP simd |
|---|---|---:|---:|
| `FP_COMP_OPS_EXE.X87` | `r0110` | 3,730 | 977 |
| `FP_COMP_OPS_EXE.SSE_FP_PACKED` | `r1010` | 0 | 1,024,009,873 |
| `FP_COMP_OPS_EXE.SSE_FP_SCALAR` | `r2010` | 4,096,081,636 | 2,067 |
| `FP_COMP_OPS_EXE.SSE_SINGLE_PRECISION` | `r4010` | 4,096,297,060 | 1,024,009,589 |
| `FP_COMP_OPS_EXE.SSE_DOUBLE_PRECISION` | `r8010` | 2,064 | 2,064 |

The counts match the auto-vectorized version: 4.096e9 scalar ops become 1.024e9 packed ops (4 floats each). The pragma vectorizes the loop, and the 4x fewer instructions drive the speedup.

### Verify using assembly output

Checked with `gcc -O1 -fopenmp-simd -S` using gcc 15.2 (not the 12.2.0 of LCC3). The kernel uses packed `mulps`/`addps` in both cases, but the memory accesses differ:

- without `aligned` clause: unaligned moves `movups`, operands are first loaded into registers
- with `aligned(a, b, c : 16)`: aligned moves `movaps`, and `mulps`/`addps` take their operand directly from memory

### Repeat the sequential and OpenMP executions when changing the data type from `float` to `double`. What can you observe?

LCC3, size 2048, 1e6 repetitions:

| version             | float [s] | double [s] |
|---------------------|----------:|-----------:|
| sequential `-O1`    |     2.683 |      2.706 |
| OpenMP simd `-O1`   |     0.510 |      1.577 |
| speedup             |      5.3x |       1.7x |

All problem sizes (speedup over sequential in brackets):

| size | seq float [s] | OpenMP float [s] | seq double [s] | OpenMP double [s] |
|---:|---:|---:|---:|---:|
| 256 | 0.340 | 0.065 (5.2x) | 0.340 | 0.133 (2.6x) |
| 512 | 0.675 | 0.133 (5.1x) | 0.675 | 0.259 (2.6x) |
| 1024 | 1.346 | 0.258 (5.2x) | 1.345 | 0.510 (2.6x) |
| 2048 | 2.685 | 0.510 (5.3x) | 2.699 | 1.573 (1.7x) |
| 4096 | 5.364 | 1.600 (3.4x) | 5.395 | 3.181 (1.7x) |
| 8192 | 10.726 | 3.237 (3.3x) | 10.870 | 6.501 (1.7x) |
| 16384 | 21.527 | 6.602 (3.3x) | 23.246 | 16.671 (1.4x) |
| 65536 | 86.592 | 36.488 (2.4x) | 95.850 | 73.033 (1.3x) |
| 131072 | 173.871 | 73.021 (2.4x) | 195.617 | 147.973 (1.3x) |

Vectorized `double` with n elements takes about as long as vectorized `float` with 2n elements: the same number of bytes and of vector instructions. Its speedup therefore drops at half the sizes.

`perf` counts for the `double` binaries:

| Event | Code | seq (double) | OpenMP simd (double) |
|---|---|---:|---:|
| `SSE_FP_PACKED` | `r1010` | 0 | 2,058,396,193 |
| `SSE_FP_SCALAR` | `r2010` | 4,096,051,933 | 2,068 |
| `SSE_SINGLE_PRECISION` | `r4010` | 0 | 0 |
| `SSE_DOUBLE_PRECISION` | `r8010` | 4,096,041,525 | 2,057,468,095 |

Observations:

- Sequential time is about the same for `float` and `double`: scalar operations cost the same (4.096e9 in both cases, counted as `SSE_DOUBLE_PRECISION` for `double`).
- Vectorized `double` is much slower -> A 16-byte register holds 2 doubles instead of 4 floats
- Cache also plays a role: the `double` arrays take 48 KiB and no longer fit in L1. The time (1.577 s) is almost that of vectorized `float` at size 4096 (1.598 s).

### Compare the effects of memory alignment

`ex2/run_ex2.sh` (section `== alignment`) covers, for sizes 2048, 4096 and 16384:

- no alignment: `./vecmadd_omp <size> 0`
- aligned allocation without clause: `./vecmadd_omp <size> <N>`
- aligned allocation with `aligned(a, b, c : N)`: `./vecmadd_omp_aligned<N> <size>`

for N = 2 to 64. A clause promising more alignment than the memory has may crash, so these binaries reject smaller values.

LCC3, `float`, 1e6 repetitions, one run each, times in seconds:

| alignment | 2048 no clause | 2048 clause | 4096 no clause | 4096 clause | 16384 no clause | 16384 clause |
|---|---:|---:|---:|---:|---:|---:|
| 0 (`malloc`) | 0.510 | - | 1.612 | - | 6.803 | - |
| 2  | 0.510 | 0.509 | 1.609 | 1.592 | 7.089 | 6.960 |
| 4  | 0.510 | 0.509 | 1.590 | 1.601 | 6.826 | 6.753 |
| 8  | 0.511 | 0.510 | 1.593 | 1.601 | 6.758 | 6.943 |
| 16 | 0.510 | **0.674** | 1.601 | 1.583 | 6.731 | 6.778 |
| 32 | 0.510 | **0.675** | 1.767 | 1.769 | 7.803 | 7.372 |
| 64 | 0.510 | **0.675** | 1.795 | 1.796 | 7.254 | 7.285 |

- **Not aligning vs. aligned allocation without clause:** no difference up to 16 (`malloc` already gives 16 byte). 32 and 64 are slower at 4096 and 16384.
- **Adding the clause:** no gain anywhere. With 16 or more at size 2048 it is about 32 % **slower**. Clauses below 16 change nothing.
- `perf` shows the same number of packed operations with `aligned16` (1,024,009,665 `SSE_FP_PACKED`), so the slowdown does not come from more FP instructions. The clause changes how memory is accessed (see assembly above).
- The intrinsics version of Exercise 3 compiles to the same loop body (`movaps` and memory operands, gcc 15.2) and takes almost the same time at 2048 (0.672 s). This suggests the same cause; why this code is slower we did not measure.

**Compared with Exercise 1:** auto-vectorization behaves like OpenMP without the clause: the same times, and the same slowdown with 32 and 64 at 4096 and 16384. The slowdown from the clause at 2048 has no counterpart there.

### How does the solution for this Exercise compare to Exercise 1? Advantages or disadvantages?

- **Advantages of OpenMP:** vectorization is requested explicitly, independent of the compiler's cost model. Works at `-O1`, is portable, and clauses like `reduction`, `aligned`, `safelen` and `simdlen` cover loops the auto-vectorizer would skip.
- **Disadvantages:** needs source changes, and if iterations are not independent the pragma silently gives wrong results. Auto-vectorization needs no code change, applies to all loops and never breaks correctness.

## Exercise 3

### Vectorize your code for `float` using `_mm_load_ps`, `_mm_add_ps`, `_mm_mul_ps`, `_mm_store_ps` (header `xmmintrin.h`)

```c
for (int i = 0; i < size; i += 4) {
    __m128 va = _mm_load_ps(&a[i]);
    __m128 vb = _mm_load_ps(&b[i]);
    __m128 vc = _mm_load_ps(&c[i]);
    va = _mm_add_ps(va, _mm_mul_ps(vb, vc));
    _mm_store_ps(&a[i], va);
}
```

`_mm_load_ps`/`_mm_store_ps` need 16-byte alignment, so the vectors are allocated with `aligned_alloc(16, ...)`. The loop advances by 4, so the size must be a multiple of 4 (other sizes are rejected).

### Compile with `-O1` without auto-vectorization flags and compare to the previous versions for your set of problem sizes. What can you observe? Is the result still correct?

1e6 repetitions, times in seconds (speedup over sequential in brackets):

| size   | seq (Ex1) | auto-vec (Ex1)  | OpenMP simd (Ex2) | intrinsics (Ex3) |
|-------:|----------:|----------------:|------------------:|-----------------:|
|    256 |     0.340 |  0.064 (5.3x)   |    0.065 (5.2x)   |    0.065 (5.2x)  |
|    512 |     0.672 |  0.132 (5.1x)   |    0.133 (5.1x)   |    0.138 (4.9x)  |
|   1024 |     1.342 |  0.258 (5.2x)   |    0.258 (5.2x)   |    0.325 (4.1x)  |
|   2048 |     2.683 |  0.509 (5.3x)   |    0.510 (5.3x)   |    0.672 (4.0x)  |
|   4096 |     5.367 |  1.593 (3.4x)   |    1.590 (3.4x)   |    1.601 (3.4x)  |
|   8192 |    10.728 |  3.231 (3.3x)   |    3.234 (3.3x)   |    3.257 (3.3x)  |
|  16384 |    21.481 |  6.488 (3.3x)   |    6.606 (3.3x)   |    6.922 (3.1x)  |
|  65536 |    86.675 | 36.462 (2.4x)   |   36.447 (2.4x)   |   36.510 (2.4x)  |
| 131072 |   173.463 | 72.982 (2.4x)   |   72.940 (2.4x)   |   73.218 (2.4x)  |

Observations:

- Intrinsics match them for most sizes, but are **noticeably slower at 1024 and 2048** and slightly slower at 512 and 16384.

### Verify any findings using `perf` as described in Exercise 1

LCC3, size 2048, 1e6 repetitions:

| Event | Code | seq | auto-vec | OpenMP simd | intrinsics |
|---|---|---:|---:|---:|---:|
| `FP_COMP_OPS_EXE.X87` | `r0110` | 2,985 | 3,162 | 1,335 | 1,145 |
| `FP_COMP_OPS_EXE.SSE_FP_PACKED` | `r1010` | 0 | 1,024,010,261 | 1,024,010,780 | 1,024,007,993 |
| `FP_COMP_OPS_EXE.SSE_FP_SCALAR` | `r2010` | 4,096,034,580 | 2,065 | 2,065 | 2,066 |
| `FP_COMP_OPS_EXE.SSE_SINGLE_PRECISION` | `r4010` | 4,096,030,015 | 1,024,011,894 | 1,024,009,836 | 1,024,005,625 |
| `FP_COMP_OPS_EXE.SSE_DOUBLE_PRECISION` | `r8010` | 2,063 | 2,065 | 2,065 | 2,066 |

Packed (1.024e9) and scalar (~0) counts match the other vectorized versions, so all three vectorize completely. These events do not explain the runtime difference (0.672 s vs 0.510 s); it must come from something else. The Exercise 2 alignment comparison points to the instruction selection: aligned loads with memory operands.

### How does the solution compare to Exercise 2 and Exercise 1? Advantages or disadvantages?

- **Performance:** Ex. 1 and 2 are identical. Ex. 3 matches them for most sizes but takes up to ~30 % longer at some (1024, 2048). Manual intrinsics are not automatically faster.
- **Advantages of intrinsics:** full control over the instructions, independent of compiler heuristics. Useful where auto-vectorization fails (shuffles, special instructions, complex data layouts).
- **Disadvantages:** more code, harder to maintain; alignment, remainders and data type are handled by hand. Tied to one instruction set (SSE: no AVX, no non-x86) and rewritten per width/type (`double` needs `_mm_*_pd`). Ex. 2 gets the same speed portably with one pragma; Ex. 1 needs no change but relies on the compiler.
