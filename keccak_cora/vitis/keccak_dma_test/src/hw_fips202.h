#ifndef HW_FIPS202_H

#define HW_FIPS202_H

#include <stdint.h>
#include <stddef.h> 

#define HW_MAX_IN 4096

typedef struct  {
    uint8_t buffer [HW_MAX_IN];
    size_t input_length;
    size_t output_counter;
    uint8_t mode;
} hw_keccak_state;

int hw_keccak_init(void);

void hw_shake256_init(hw_keccak_state *state);
void hw_shake256_absorb(hw_keccak_state *state, const uint8_t *in, size_t inlen);
void hw_shake256_finalize(hw_keccak_state *state);
void hw_shake256_squeeze(uint8_t *out, size_t outlen, hw_keccak_state *state);
void hw_shake256_squeezeblocks(uint8_t *out, size_t nblocks, hw_keccak_state *state);
void hw_shake256(uint8_t *out, size_t outlen, const uint8_t *in, size_t inlen);

void hw_shake128_init(hw_keccak_state *state);
void hw_shake128_absorb(hw_keccak_state *state, const uint8_t *in, size_t inlen);
void hw_shake128_finalize(hw_keccak_state *state);
void hw_shake128_squeeze(uint8_t *out, size_t outlen, hw_keccak_state *state);
void hw_shake128_squeezeblocks(uint8_t *out, size_t nblocks, hw_keccak_state *state);
void hw_shake128(uint8_t *out, size_t outlen, const uint8_t *in, size_t inlen);

#endif
