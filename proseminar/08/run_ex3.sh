#!/usr/bin/env bash
# Runs STREAM (all 8 hardware threads, pinned) at fixed CPU frequencies and measures energy.
# Needs: sudo (for cpupower) and kernel.perf_event_paranoid=0
set -euo pipefail
cd "$(dirname "$0")"

FREQS=${FREQS:-"800 1200 1600 2000 2400 2800 3200 3600 4000"} # MHz
REPS=${REPS:-3}
OUT=results_ex3.csv

gcc -O3 -march=native -fopenmp -DSTREAM_ARRAY_SIZE=20000000 -DNTIMES=50 stream/stream.c -o stream_omp
export OMP_NUM_THREADS=8 OMP_PROC_BIND=close OMP_PLACES=threads

# Restore the default frequency range at the end, also on Ctrl+C
trap 'sudo cpupower frequency-set -d 400MHz -u 4000MHz > /dev/null' EXIT

echo "freq_mhz,rep,wall_s,triad_MBs,pkg_J,ram_J" > "$OUT"
for f in $FREQS; do
	sudo cpupower frequency-set -d "${f}MHz" -u "${f}MHz" > /dev/null # min = max -> fixed frequency
	sleep 1
	for rep in $(seq "$REPS"); do
		t0=$(date +%s.%N)
		perf stat -a -x, -o perf.tmp -e power/energy-pkg/,power/energy-ram/ ./stream_omp > stream.tmp
		t=$(echo "$(date +%s.%N) - $t0" | bc)
		triad=$(awk '/^Triad/ {print $2}' stream.tmp)
		pkg=$(awk -F, '/energy-pkg/ {print $1}' perf.tmp)
		ram=$(awk -F, '/energy-ram/ {print $1}' perf.tmp)
		echo "$f,$rep,$t,$triad,$pkg,$ram" | tee -a "$OUT"
	done
done
rm -f perf.tmp stream.tmp

echo
echo "freq_mhz,wall_s,triad_MBs,pkg_J,ram_J,avg_W"
awk -F, 'NR > 1 { f = $1; t[f] += $3; b[f] += $4; e[f] += $5; r[f] += $6; c[f]++ }
	END { for (f in t) printf "%d,%.2f,%.0f,%.1f,%.1f,%.1f\n", f, t[f]/c[f], b[f]/c[f], e[f]/c[f], r[f]/c[f], e[f]/t[f] }' "$OUT" | sort -n
