#!/usr/bin/env bash
# Measures time and package/core energy of pi_wait for busy / yield / sleep waiting.
# Needs: sudo sysctl kernel.perf_event_paranoid=0
set -euo pipefail
cd "$(dirname "$0")"

SAMPLES=${SAMPLES:-250000000}
REPS=${REPS:-5}
OUT=results_ex2.csv

mpicc -O2 -Wall -Wextra -o pi_wait pi_wait.c
echo "mode,ranks,rep,wall_s,pkg_J,cores_J" > "$OUT"

run() { # mode ranks
	local mode=$1 n=$2 yield=0 arg=""
	[ "$mode" = yield ] && yield=1
	[ "$mode" = sleep ] && arg=sleep
	for rep in $(seq "$REPS"); do
		t0=$(date +%s.%N)
		perf stat -a -x, -o perf.tmp -e power/energy-pkg/,power/energy-cores/ \
			mpiexec --use-hwthread-cpus --oversubscribe -n "$n" \
			--mca mpi_yield_when_idle "$yield" ./pi_wait "$SAMPLES" $arg > run.tmp
		t=$(echo "$(date +%s.%N) - $t0" | bc)
		pkg=$(awk -F, '/energy-pkg/ {print $1}' perf.tmp)
		cores=$(awk -F, '/energy-cores/ {print $1}' perf.tmp)
		echo "$mode,$n,$rep,$t,$pkg,$cores" | tee -a "$OUT"
		sleep 2 # let the CPU cool down a bit between runs
	done
}

for n in 8 16; do
	for mode in busy yield sleep; do
		run "$mode" "$n"
	done
done
rm -f perf.tmp run.tmp

# Mean time, energy and average power per configuration
echo "mode,ranks,wall_s,pkg_J,avg_W"
awk -F, 'NR > 1 { k = $1 "," $2; t[k] += $4; e[k] += $5; c[k]++ }
	END { for (k in t) printf "%s,%.2f,%.1f,%.1f\n", k, t[k]/c[k], e[k]/c[k], e[k]/t[k] }' "$OUT" | sort
