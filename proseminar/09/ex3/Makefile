CC = gcc
CFLAGS = -std=gnu11 -Wall -Werror -Wextra

.PHONY: all
all: vecmadd_sse

.PHONY: clean
clean:
	$(RM) vecmadd_sse

# manual SSE vectorization, -O1 only (no auto-vectorization flag)
vecmadd_sse: vecmadd.c
	$(CC) $(CFLAGS) -O1 -o $@ $<
