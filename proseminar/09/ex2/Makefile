CC = gcc
CFLAGS = -std=gnu11 -Wall -Werror -Wextra

ALIGNMENTS = 2 4 8 16 32 64
BINS = vecmadd_seq vecmadd_omp vecmadd_seq_double vecmadd_omp_double
CLAUSE_BINS = $(ALIGNMENTS:%=vecmadd_omp_aligned%)

.PHONY: all
all: $(BINS) $(CLAUSE_BINS)

.PHONY: clean
clean:
	$(RM) $(BINS) $(CLAUSE_BINS)

# sequential reference: pragma ignored (no -fopenmp-simd), -O1 only
vecmadd_seq: vecmadd.c
	$(CC) $(CFLAGS) -Wno-unknown-pragmas -O1 -o $@ $<

# OpenMP-vectorized: no thread parallelism, no auto-vectorization flag
vecmadd_omp: vecmadd.c
	$(CC) $(CFLAGS) -O1 -fopenmp-simd -fopt-info-vec -o $@ $<

vecmadd_seq_double: vecmadd.c
	$(CC) $(CFLAGS) -Wno-unknown-pragmas -O1 -DTYPE=double -o $@ $<

vecmadd_omp_double: vecmadd.c
	$(CC) $(CFLAGS) -O1 -fopenmp-simd -DTYPE=double -fopt-info-vec -o $@ $<

# as vecmadd_omp, plus aligned(a, b, c : N)
vecmadd_omp_aligned%: vecmadd.c
	$(CC) $(CFLAGS) -O1 -fopenmp-simd -DCLAUSE_ALIGN=$* -o $@ $<
