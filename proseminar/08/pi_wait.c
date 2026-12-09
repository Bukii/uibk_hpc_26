// Only rank 0 computes pi; all other ranks go straight to MPI_Gather.
// Usage: ./pi_wait SAMPLES [sleep]
//   "sleep": wait with MPI_Igather + MPI_Test + nanosleep instead of blocking
#include <mpi.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

int main(int argc, char **argv)
{
	MPI_Init(&argc, &argv);

	int rank, size;
	MPI_Comm_rank(MPI_COMM_WORLD, &rank);
	MPI_Comm_size(MPI_COMM_WORLD, &size);

	uint64_t samples = argc > 1 ? strtoull(argv[1], NULL, 10) : 200000000ULL;
	double start = MPI_Wtime();

	uint64_t inside = 0;
	if (rank == 0) {
		unsigned int seed = 12345;
		for (uint64_t i = 0; i < samples; ++i) {
			double x = (double)rand_r(&seed) / RAND_MAX;
			double y = (double)rand_r(&seed) / RAND_MAX;
			if (x * x + y * y <= 1.0)
				++inside;
		}
	}

	// All other ranks arrive here immediately
	uint64_t all[size];
	if (argc > 2 && strcmp(argv[2], "sleep") == 0) {
		MPI_Request req;
		MPI_Igather(&inside, 1, MPI_UINT64_T, all, 1, MPI_UINT64_T, 0, MPI_COMM_WORLD, &req);
		int done = 0;
		const struct timespec pause = {0, 1000000}; // 1 ms
		MPI_Test(&req, &done, MPI_STATUS_IGNORE);
		while (!done) {
			nanosleep(&pause, NULL); // give the core back to the OS
			MPI_Test(&req, &done, MPI_STATUS_IGNORE);
		}
	} else {
		MPI_Gather(&inside, 1, MPI_UINT64_T, all, 1, MPI_UINT64_T, 0, MPI_COMM_WORLD);
	}

	if (rank == 0) {
		uint64_t total = 0;
		for (int r = 0; r < size; ++r)
			total += all[r];
		printf("ranks = %d\n", size);
		printf("pi    = %.6f\n", 4.0 * (double)total / (double)samples);
		printf("time  = %.3f s\n", MPI_Wtime() - start);
	}

	MPI_Finalize();
	return EXIT_SUCCESS;
}
