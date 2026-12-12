#!/bin/bash
#SBATCH --partition=lva
#SBATCH --job-name vecmadd1
#SBATCH --output=output_ex1.log
#SBATCH --ntasks=1
#SBATCH --exclusive

# usage: module load gcc/12.2.0; make; sbatch run_ex1.sh
SIZES="256 512 1024 2048 4096 8192 16384 65536 131072"

for size in $SIZES; do
    echo "== size $size"
    ./vecmadd_seq $size
    ./vecmadd_vec $size
done

echo "== alignment (0 = plain malloc)"
for size in 2048 4096 16384; do
    for align in 0 2 4 8 16 32 64; do
        ./vecmadd_seq $size $align
        ./vecmadd_vec $size $align
    done
done

echo "== perf, size 2048"
# umask first, then event code: rUUEE
for ev in r0110:X87 r0210:MMX r0410:SSE_FP r1010:SSE_FP_PACKED r2010:SSE_FP_SCALAR r4010:SSE_SINGLE r8010:SSE_DOUBLE; do
    for exe in vecmadd_seq vecmadd_vec; do
        echo "-- $exe ${ev#*:}"
        perf stat -e ${ev%%:*} ./$exe 2048 2>&1
    done
done
