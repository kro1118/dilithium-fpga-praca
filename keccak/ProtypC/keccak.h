#ifndef KECCAK_H 
#define KECCAK_H
#include <stdint.h>
#include <stddef.h>

// Struktura z jedną zmienną. W przypadku prób optymalizacji nie będzie problemu z dodaniem np. bufora pamięci
typedef struct ShakeContext {
    uint64_t lines [25]; // 1600 bitów jest reprezentowane w postaci równoległoboku 5x5x64 bity (każda linia to 64 bitowy rejestr).
} ShakeContext;

void shake256_absorb(ShakeContext *ctx, unsigned char buffer []);
void shake256_finalize(ShakeContext *ctx, unsigned char buffer [], size_t bytes_read);
void shake256_squeeze(ShakeContext *ctx, unsigned char output [], size_t bytes_to_show);

#endif