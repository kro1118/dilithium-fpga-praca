#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
#include "../randombytes.h"
#include "../sign.h"

#define MLEN 59
#define CTXLEN 14 
#define NTESTS 10000

static inline uint64_t get_time_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

int main(void)  
{
  size_t i, j;
  int ret;
  size_t mlen, smlen;
  uint8_t b;
  uint8_t ctx[CTXLEN] = {0};
  uint8_t m[MLEN + CRYPTO_BYTES];
  uint8_t m2[MLEN + CRYPTO_BYTES];
  uint8_t sm[MLEN + CRYPTO_BYTES];
  uint8_t pk[CRYPTO_PUBLICKEYBYTES];
  uint8_t sk[CRYPTO_SECRETKEYBYTES];
  uint64_t t_start, t_end, dt;
  uint64_t total_keygen = 0, min_keygen = UINT64_MAX;
  uint64_t total_sign   = 0, min_sign   = UINT64_MAX;
  uint64_t total_verify = 0, min_verify = UINT64_MAX;

  snprintf((char*)ctx,CTXLEN,"test_dilitium");

  for(i = 0; i < NTESTS; ++i) {
    randombytes(m, MLEN);

    t_start = get_time_ns();
    crypto_sign_keypair(pk, sk);
    t_end = get_time_ns();
    dt = t_end - t_start;
    total_keygen += dt;
    if (dt < min_keygen) min_keygen = dt;

    t_start = get_time_ns();
    crypto_sign(sm, &smlen, m, MLEN, ctx, CTXLEN, sk);
    t_end = get_time_ns();

    dt = t_end - t_start;
    total_sign += dt;
    if (dt < min_sign) min_sign = dt;

    t_start = get_time_ns();
    ret = crypto_sign_open(m2, &mlen, sm, smlen, ctx, CTXLEN, pk);
    t_end = get_time_ns();
    dt = t_end - t_start;
    total_verify += dt;
    if (dt < min_verify) min_verify = dt;

    if(ret) {
      fprintf(stderr, "Verification failed\n");
      return -1;
    }
    if(smlen != MLEN + CRYPTO_BYTES) {
      fprintf(stderr, "Signed message lengths wrong\n");
      return -1;
    }
    if(mlen != MLEN) {
      fprintf(stderr, "Message lengths wrong\n");
      return -1;
    }
    for(j = 0; j < MLEN; ++j) {
      if(m2[j] != m[j]) {
        fprintf(stderr, "Messages don't match\n");
        return -1;
      }
    }

    randombytes((uint8_t *)&j, sizeof(j));
    do {
      randombytes(&b, 1);
    } while(!b);
    sm[j % (MLEN + CRYPTO_BYTES)] += b;
    ret = crypto_sign_open(m2, &mlen, sm, smlen, ctx, CTXLEN, pk);
    if(!ret) {
      fprintf(stderr, "Trivial forgeries possible\n");
      return -1;
    }
  }

   printf("\n=== BENCHMARK RESULTS (%d tests) ===\n", NTESTS);
  printf("KeyGen:\n");
  printf("  Average: %.2f us (%.0f ops/sec)\n", 
         (double)total_keygen / NTESTS / 1000.0, 
         1e9 / ((double)total_keygen / NTESTS));
  printf("  Minimum: %.2f us\n", (double)min_keygen / 1000.0);

  printf("Sign:\n");
  printf("  Average: %.2f us (%.0f ops/sec)\n", 
         (double)total_sign / NTESTS / 1000.0, 
         1e9 / ((double)total_sign / NTESTS));
  printf("  Minimum: %.2f us\n", (double)min_sign / 1000.0);

  printf("Verify:\n");
  printf("  Average: %.2f us (%.0f ops/sec)\n", 
         (double)total_verify / NTESTS / 1000.0, 
         1e9 / ((double)total_verify / NTESTS));
  printf("  Minimum: %.2f us\n\n", (double)min_verify / 1000.0);

  printf("CRYPTO_PUBLICKEYBYTES = %d\n", CRYPTO_PUBLICKEYBYTES);
  printf("CRYPTO_SECRETKEYBYTES = %d\n", CRYPTO_SECRETKEYBYTES);
  printf("CRYPTO_BYTES = %d\n", CRYPTO_BYTES);

  return 0;
}
