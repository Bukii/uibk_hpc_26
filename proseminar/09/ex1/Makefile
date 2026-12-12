CC = gcc
CFLAGS = -std=gnu11 -Wall -Werror -Wextra

.PHONY: all
all: vecmadd_seq vecmadd_vec

.PHONY: clean
clean:
	$(RM) vecmadd_seq vecmadd_vec

# baseline: -O1 only
vecmadd_seq: vecmadd.c
	$(CC) $(CFLAGS) -O1 -o $@ $<

# auto-vectorized: -O1 plus only the vectorizer
vecmadd_vec: vecmadd.c
	$(CC) $(CFLAGS) -O1 -ftree-vectorize -fopt-info-vec -o $@ $<
