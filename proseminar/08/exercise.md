# Assignment 08

## Exercise 1

### CPU model

Intel Core i7-8550U (Kaby Lake R), 4 cores / 8 threads, 1 socket, 0.4–4.0 GHz, TDP 15 W.

### Instrumentation

The CPU supports **Intel RAPL** (Running Average Power Limit): energy counters that the CPU updates itself.
Linux exposes them in `/sys/class/powercap/intel-rapl*` and as `perf` events (`power/energy-*`).

### Scope

| domain | covers |
|---|---|
| package | whole CPU chip (cores, caches, iGPU, memory controller) |
| cores | the 4 CPU cores together |
| gpu (uncore) | integrated GPU |
| dram | the RAM |
| psys | CPU + parts of the laptop board |

- Only per package, not per core or per process. Everything running on the machine is included.
- Not covered: the discrete NVIDIA MX150, SSD, display, power supply.

### Resolution / accuracy

- Resolution about 61 µJ, updated about every 1 ms, so very short runs are not meaningful.
- 32-bit counter that wraps after about 262 kJ (a few hours under load).
- Values come from the voltage regulator rather than a pure model and match real consumption well. The resolution is
  much finer than the actual accuracy.
- Reading the counters needs root.

### Tool

`perf` reads the counters before and after a program and prints the energy (J) and elapsed time:

```bash
sudo perf stat -a -e power/energy-pkg/,power/energy-cores/,power/energy-ram/ ./my_program
```

## Exercise 2

### Program

`pi_wait.c`: only rank 0 computes pi (250M samples), all other ranks go straight to `MPI_Gather` and wait there.

Three ways of waiting:

- **busy**: default `MPI_Gather`
- **yield**: `mpiexec --mca mpi_yield_when_idle 1`
- **sleep**: `./pi_wait 250000000 sleep` uses `MPI_Igather` + `MPI_Test` with `nanosleep(1 ms)` in a loop

`run_ex2.sh` runs each case 5 times with `perf stat -a -e power/energy-pkg/,power/energy-cores/` (raw data in `results_ex2.csv`).

### Results (package energy, mean of 5 runs)

| mode | ranks | wall time | energy | avg. power | CPU load |
|---|---|---|---|---|---|
| busy | 8 | 6.65 s | 310 J | 46.7 W | ~120% |
| yield | 8 | 6.81 s | 321 J | 47.2 W | ~130% |
| sleep | 8 | 6.45 s | 300 J | 46.6 W | ~120% |
| busy | 16 | 7.88 s | 383 J | 48.7 W | ~175% |
| yield | 16 | 8.15 s | 366 J | 45.0 W | ~185% |
| sleep | 16 | 8.07 s | 373 J | 46.3 W | ~120% |

For comparison: idle machine 2.4 W; rank 0 alone (`mpiexec -n 1`) 3.0 s, 77 J, 23 W.

### Discussion

- **All three modes behave the same.** With `MPI_Gather` the non-root ranks only *send* one small value. The message is
  sent eagerly, so the call returns immediately and nobody busy-waits in the gather. The ranks wait in `MPI_Finalize`
  instead, and OpenMPI waits there with short `nanosleep` calls (about 4% CPU per rank). So the busy / yield setting has no effect.
- **Still, power doubles** compared to rank 0 alone (47 W vs. 23 W), and rank 0 gets slower (6.5 s vs. 3.0 s). The 7 waiting
  ranks wake up very often. A likely explanation is that this keeps all cores out of their deep sleep states and at a high
  shared voltage. Rank 0 also has to share its core with `mpiexec` and these wakeups (only ~85% CPU).
  So "almost idle" polling processes can cost as much as real work.
- **Stability**: energy and time vary by about 2–5% between runs. RAPL measures the whole package, so background
  processes (desktop, browser), temperature and turbo all add noise. The laptop was charging during the runs.
- **Oversubscription** (16 ranks on 8 hardware threads): about 20% slower and more energy, because more waiting processes
  wake up and compete with rank 0. Again no clear difference between the modes.
- **Side note**: with `MPI_Allreduce` (all ranks really block until rank 0 is done) the modes do differ: busy waiting
  keeps all 8 threads at 100%, yield does not help on Linux (`sched_yield()` returns immediately when no other process wants the core),
  and only the `MPI_Test` + `nanosleep` variant frees the cores.

### Spreadsheet values (8 ranks = 8 hardware threads)

| mode | wall time | energy | avg. power |
|---|---|---|---|
| busy | 6.65 s | 310 J | 46.7 W |

## Exercise 3

### Setup

- STREAM from <https://github.com/jeffhammond/STREAM>, compiled with
  `gcc -O3 -march=native -fopenmp -DSTREAM_ARRAY_SIZE=20000000 -DNTIMES=50`
  (160 MB per array, much larger than the 8 MB L3 cache)
- 8 OpenMP threads, pinned: `OMP_NUM_THREADS=8 OMP_PROC_BIND=close OMP_PLACES=threads`
- Fixed frequency by setting min = max: `sudo cpupower frequency-set -d 2000MHz -u 2000MHz`
  (same as writing `scaling_min_freq` / `scaling_max_freq` in `/sys/devices/system/cpu/cpu*/cpufreq/`)
- `run_ex3.sh` runs 9 frequencies (800–4000 MHz) 3 times each and measures package + RAM energy with `perf`
  (raw data in `results_ex3.csv`)

### Results (mean of 3 runs)

| freq [MHz] | wall time | Triad [MB/s] | package energy | RAM energy | avg. package power |
|---|---|---|---|---|---|
| 800 | 8.81 s | 9654 | 35.9 J | 27.9 J | 4.1 W |
| 1200 | 5.86 s | 14410 | 37.8 J | 24.3 J | 6.5 W |
| 1600 | 4.89 s | 16887 | 48.3 J | 22.4 J | 9.9 W |
| 2000 | 4.63 s | 17843 | 65.0 J | 21.8 J | 14.1 W |
| 2400 | 4.50 s | 18367 | 89.2 J | 21.5 J | 19.8 W |
| 2800 | 4.40 s | 18706 | 123.6 J | 21.4 J | 28.1 W |
| 3200 | 4.34 s | 18866 | 174.0 J | 21.2 J | 40.1 W |
| 3600 | 4.35 s | 18846 | 203.9 J | 21.2 J | 46.9 W |
| 4000 | 4.38 s | 18843 | 177.5 J | 21.3 J | 40.5 W |

### Discussion

- **Bandwidth saturates early.** STREAM is memory-bound. From 800 to 1600 MHz the bandwidth almost doubles, but above
  ~2400 MHz it stays at ~18.8 GB/s: the RAM is the limit, not the cores.
- **Power grows much faster than frequency.** From 1600 to 3200 MHz (2x frequency) the package power goes from 10 W to
  40 W (4x). Higher frequency also needs a higher voltage, and dynamic power grows with f·V².
- **So energy explodes at high frequency**: 2800–4000 MHz is only ~5% faster than 2000 MHz but uses 2–3x the energy.
  The cores just wait faster for memory.
- **Lowest energy** is at low frequency: 800–1200 MHz for the package alone. If RAM is included, 1200 MHz is
  the best (62 J vs. 64 J at 800 MHz), because at 800 MHz the run takes longer and the RAM keeps using power.
  A good trade-off is ~1600 MHz: 90% of the bandwidth for about a quarter of the package energy at max frequency.
- **3600 / 4000 MHz**: the i7-8550U cannot run all cores at 4 GHz (max turbo with all cores is lower), and the
  power limits kick in. So these two settings behave about the same, and their energy varies more (±4–10%).
  All other settings vary by only 0–2%.

### Spreadsheet values

| | energy | Triad bandwidth |
|---|---|---|
| highest energy (3600 MHz) | 203.9 J | 18846 MB/s |
| lowest energy (800 MHz) | 35.9 J | 9654 MB/s |
