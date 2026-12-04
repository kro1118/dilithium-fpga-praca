#include <stdint.h>
#include "params.h"
#include "symmetric.h"
#include "fips202.h"

void dilithium_shake128_stream_init(hw_keccak_state *state, const uint8_t seed[SEEDBYTES], uint16_t nonce)
{
  uint8_t t[2];
  t[0] = nonce;
  t[1] = nonce >> 8;

  hw_shake128_init(state);
  hw_shake128_absorb(state, seed, SEEDBYTES);
  hw_shake128_absorb(state, t, 2);
  hw_shake128_finalize(state);
}

void dilithium_shake256_stream_init(hw_keccak_state *state, const uint8_t seed[CRHBYTES], uint16_t nonce)
{
  uint8_t t[2];
  t[0] = nonce;
  t[1] = nonce >> 8;

  hw_shake256_init(state);
  hw_shake256_absorb(state, seed, CRHBYTES);
  hw_shake256_absorb(state, t, 2);
  hw_shake256_finalize(state);
}
