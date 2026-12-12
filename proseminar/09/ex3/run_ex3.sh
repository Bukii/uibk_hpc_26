#!/bin/bash
#SBATCH --partition=lva
#SBATCH --job-name vecmadd3
#SBATCH --output=output_ex3.log
#SBATCH --ntasks=1
#SBATCH --exclusive

# usage: module load gcc/12.2.0; make -C ../ex1; make -C ../ex2; make; sbatch run_ex3.sh
SIZES="256 512 1024 2048 4096 8192 16384 65536 131072"

for size in $SIZES; do
    echo "== size $size"
    ../ex1/vecmadd_seq $size
    ../ex1/vecmadd_vec $size
    ../ex2/vecmadd_omp $size
    ./vecmadd_sse $size
done

echo "== perf, size 2048"
# umask first, then event code: rUUEE
for ev in r0110:X87 r1010:SSE_FP_PACKED r2010:SSE_FP_SCALAR r4010:SSE_SINGLE r8010:SSE_DOUBLE; do
    for exe in ../ex1/vecmadd_seq ../ex1/vecmadd_vec ../ex2/vecmadd_omp ./vecmadd_sse; do
        echo "-- $exe ${ev#*:}"
        perf stat -e ${ev%%:*} $exe 2048 2>&1
    done
done
