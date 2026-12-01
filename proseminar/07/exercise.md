# Assignment 07

## Exercise 1

### Which one-sided method did you choose and why?

`MPI_Put` with `MPI_Win_fence`. It replaces the `MPI_Allgatherv` that shared the new positions after every timestep.

- All ranks exchange data in every step with sizes and offsets known in advance, and all positions must have arrived before the next force computation
- Each rank writes different part of the position array
- With `Put`, the owner of a block pushes it as soon as it is updated

### How is the one-sided communication done?

1. **Window:** `MPI_Win_allocate` allocates the position array of all `N` particles on every rank and makes it accessible to the other ranks. The displacement unit is one `double`.
2. **Local update:** each rank moves its own block of particles
3. **Open the epoch:** the first `MPI_Win_fence` starts the phase in which remote accesses are allowed
4. **Transfer:** each rank writes its block into the window of every other rank. Since all windows have the same layout, the offset is the same locally and remotely. The targets are not involved and post no receive.
5. **Close the epoch:** the second `MPI_Win_fence` completes all transfers. Now the blocks can be read.

```c
MPI_Win_fence(MPI_MODE_NOPRECEDE, win); // "my local work is done, my window may now be written to"
for (int k = 1; k < size; ++k) {
    const int target = (rank + k) % size;   // in each round, every rank is the target of exactly one sender
    MPI_Put(pos + offset, count, MPI_DOUBLE,           // own block (origin)
            target, offset, count, MPI_DOUBLE, win);   // same place on target
}
MPI_Win_fence(MPI_MODE_NOSTORE | MPI_MODE_NOPUT | MPI_MODE_NOSUCCEED, win);
```

The assertions allow MPI to optimize:

- no transfers precede the first fence (`NOPRECEDE`)
- or follow the second (`NOSUCCEED`)
- the window was not written locally during the epoch (`NOSTORE`)
- and nothing is put into it before the next fence (`NOPUT`).

### What are the trade-offs with respect to the other one-sided methods?

| method | advantage | disadvantage here |
|---|---|---|
| fence (chosen) | simple, one clear completion point | all ranks synchronize and wait for the slowest |
| post/start/complete/wait | synchronizes only named groups | every group would contain all other ranks: more code, little gain |
| lock/unlock | targets do not take part | targets cannot tell when data has arrived: needs flush plus barrier or notification |
| shared memory window | no copies within a node | only works within a node, a second exchange between nodes is still needed |

### Speedup and efficiency compared to two-sided communication

- 1–96 ranks
- `N` = 1000, 2500, 5000, 10000
- `θ` = 0, 0.5, 1, 100 timesteps
- one run per configuration
- relative to 1 rank

![Speedup and efficiency](scaling.svg)

![Total and communication time](comm.svg)

Results at 96 ranks ([all runs](nbody_rma_420868.csv)), `allgatherv` / `put`:

| `θ` | `N` | time (s) | speedup | efficiency |
|---:|---:|---:|---:|---:|
| 0 | 1000 | 0.035 / 0.381 | 53.0 / 4.9 | 55% / 5% |
| 0 | 10000 | 2.158 / 2.620 | 86.4 / 71.2 | 90% / 74% |
| 0.5 | 1000 | 0.070 / 0.421 | 25.6 / 4.3 | 27% / 4% |
| 0.5 | 10000 | 1.146 / 1.548 | 27.4 / 20.3 | 29% / 21% |
| 1 | 1000 | 0.053 / 0.413 | 15.4 / 2.0 | 16% / 2% |
| 1 | 10000 | 0.776 / 1.189 | 12.5 / 8.1 | 13% / 8% |

**Observations**

- **One node (up to 12 ranks):** both versions perform about the same (`put` between 7% faster and 2% slower)
- **Several nodes (24 ranks and more):** `put` is slower in all cases but one (`θ = 0.5`, `N = 5000`, 24 ranks). On 96 ranks it takes 1.2 to 11 times as long, and for `N = 1000` it gets slower when going beyond 12 ranks.
- **Communication:** on 96 ranks `put` needs 0.36–0.66 s, `allgatherv` 0.016–0.27 s. From `N = 1000` to 10000 the data grows tenfold, but the time of `put` less than doubles, so the amount of data is not what mainly limits it.
- **Likely reason for the remaining gap:** every step needs two collective fences and `P (P - 1)` = 9120 puts, while the MPI library can use an optimized algorithm for `MPI_Allgatherv`
- **Problem size:** larger `N` means more computation per rank, so the gap shrinks (`θ = 0`, 96 ranks: from 11 times at `N = 1000` to 1.2 times at 10000). With Barnes–Hut, efficiency is low for both versions, also because every rank builds the whole tree (about half of the `allgatherv` runtime on 96 ranks for `N = 10000`, `θ = 0.5`).

One-sided communication therefore gave **no speedup** on several nodes.

### Maximum number of particles (10000 timesteps, under 10 s, 96 ranks)

| `θ` | `allgatherv` | `put` |
|---:|---:|---:|
| 0 | 1920 | **1536** |
| 0.5 | 1320 | 876 |
| 1 | **1992** | 1152 |
