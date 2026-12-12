#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#define REPETITIONS 1000000L // fixed by the assignment

static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

// alignment 0: plain malloc, otherwise aligned_alloc with that alignment
static float* allocate(size_t size, size_t alignment) {
    size_t bytes = size * sizeof(float);
    if (alignment == 0) return malloc(bytes);
    // aligned_alloc wants a multiple of the alignment
    bytes = (bytes + alignment - 1) / alignment * alignment;
    return aligned_alloc(alignment, bytes);
}

int main(int argc, char** argv) {
    if (argc != 2 && argc != 3) {
        fprintf(stderr, "Usage: %s <size> [alignment]\n", argv[0]);
        return EXIT_FAILURE;
    }
    const int size = atoi(argv[1]);
    const long repetitions = REPETITIONS;
    const int alignment = argc == 3 ? atoi(argv[2]) : 0;
    if (alignment < 0 || (alignment & (alignment - 1)) != 0) {
        fprintf(stderr, "alignment must be 0 or a power of two\n");
        return EXIT_FAILURE;
    }
    if (size <= 0) {
        fprintf(stderr, "size must be positive\n");
        return EXIT_FAILURE;
    }

    float* a = allocate(size, alignment);
    float* b = allocate(size, alignment);
    float* c = allocate(size, alignment);
    if (!a || !b || !c) return EXIT_FAILURE;

    // constants chosen such that every intermediate value is exactly
    // representable in float (a grows by 0.5 per run, max 5e5 < 2^24)
    for (int i = 0; i < size; ++i) {
        a[i] = 0.0f;
        b[i] = 1.0f;
        c[i] = 0.5f;
    }

    double start = now();
    for (long run = 0; run < repetitions; ++run) {
        for (int i = 0; i < size; ++i) {
            a[i] += b[i] * c[i];
        }
    }
    double end = now();

    // verification: every a[i] must equal repetitions * 0.5
    const float expected = 0.5f * (float)repetitions;
    int errors = 0;
    double sum = 0.0;
    for (int i = 0; i < size; ++i) {
        if (a[i] != expected) ++errors;
        sum += a[i];
    }

    // alignment is only a minimum, so also report the addresses actually obtained
    printf("align=%d mod64=%d,%d,%d ", alignment, (int)((uintptr_t)a % 64),
           (int)((uintptr_t)b % 64), (int)((uintptr_t)c % 64));
    printf("size=%d reps=%ld time=%.6f s checksum=%.1f expected=%.1f %s\n", size,
           repetitions, end - start, sum, (double)expected * size,
           errors ? "FAILED" : "OK");

    free(a);
    free(b);
    free(c);
    return errors ? EXIT_FAILURE : EXIT_SUCCESS;
}
