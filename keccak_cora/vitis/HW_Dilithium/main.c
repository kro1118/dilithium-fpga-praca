#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include "xiltimer.h"       // licznik czasu A9 (z BSP)
#include "xtimer_config.h"
#include "xparameters.h"   // częstotliwość CPU
#include "xil_cache.h"
#include "sign.h"          // crypto_sign_keypair / crypto_sign / crypto_sign_open
#include "randombytes.h"
#include "fips202.h"  
#include "xil_io.h"
#include "hw_fips202.h"
#include "prof.h"

#define CPU_HZ    ((uint64_t)XPAR_CPU_CORE_CLOCK_FREQ_HZ)
#define TIMER_HZ  ((uint64_t)COUNTS_PER_SECOND)

// Takie same parametry jak na laptopie
#define NTESTS  1000
#define WARMUP  10
#define MLEN    59
#define CTXLEN  14

// Do obliczania liczby wywołań keccaka, ze względu na mały wpływ optymalizacji
void keccak_permute_bench(uint64_t state[25]);
#define NPERM 10000
static uint64_t kstate[25];

// Do ładnych wydruków
static const char *const prof_names[PROF_NCAT] = {
    [PROF_NTT]                = "NTT",
    [PROF_INV_NTT]            = "INVNTT",
    [PROF_MULTIPLICATION_NTT] = "mnożenia po NTT",
    [PROF_MUL_C]              = "mnożenia przez wyzwanie c",
    [PROF_EXPAND_A]           = "próbkowania macierzy A",
    [PROF_EXPAND_S]           = "próbkowania sekretów s1, s2",
    [PROF_EXPAND_MASK]        = "rozpakowania maski y",
    [PROF_CHALLENGE]          = "losowania wyzwania c",
    [PROF_PL_PREP]            = "przygotowania danych dla PL",
    [PROF_PL_DMA]             = "transferu i obliczeń w PL",
    [PROF_PL_RECV]            = "odbioru wyniku z PL",
    [PROF_RNG]                = "generatora losowości benchmarku",
};

static const char *const prof_op_names[PROF_NOP] = {
    [PROF_OP_KEYGEN] = "Generacja klucza",
    [PROF_OP_SIGN]   = "Podpis",
    [PROF_OP_VERIFY] = "Weryfikacja",
};


// Kod dostarcza zawsze ten sam ciąg bitów, nie zapewnia losowości, tylko do testów
static const keccak_state rng_init = {{0x1F, [20] = (1ULL << 63)}, SHAKE128_RATE};
static keccak_state rng;

// Do porównania
static keccak_state hst;

//  Deklaracje do testów
static uint8_t pk[CRYPTO_PUBLICKEYBYTES];
static uint8_t sk[CRYPTO_SECRETKEYBYTES];
static uint8_t m[MLEN], m2[MLEN + CRYPTO_BYTES], sm[MLEN + CRYPTO_BYTES];
static uint8_t ctx[CTXLEN];

static void randombytes_reset(void) {
    rng = rng_init;         
}

void randombytes(uint8_t *out, size_t outlen) {
    shake128_squeeze(out, outlen, &rng);
}

static double ticks_to_us(uint64_t t)       { return (double)t * 1e6 / TIMER_HZ; }
static uint64_t ticks_to_cycles(uint64_t t) { return t * (CPU_HZ / TIMER_HZ); }   // = t * 2

static inline uint64_t ticks(void) {
    XTime t;
    XTime_GetTime(&t);
    return t;
}

// Struktura do przetrzymywania statystyk testów
typedef struct { uint64_t sum, min, max; } stat_t;

static void stat_add(stat_t *s, uint64_t dt) {
    s->sum += dt;
    if (dt < s->min) s->min = dt;
    if (dt > s->max) s->max = dt;
}

static int check_iteration(int ret, size_t smlen, size_t mlen) {
    if (ret) {
        printf("BŁĄD: Weryfikacja podpisu nie przeszła\n");
        return -1;
    }
    if (smlen != MLEN + CRYPTO_BYTES || mlen != MLEN) {
        printf("BŁĄD: Zła długość (smlen=%u, mlen=%u)\n", (unsigned)smlen, (unsigned)mlen);
        return -1;
    }
    if (memcmp(m, m2, MLEN)) {
        printf("BŁĄD: Odzyskana wiadomość różni sie od oryginału\n");
        return -1;
    }
    return 0;
}


int main (void) {
    uint64_t t0;
    size_t smlen, mlen;
    int ret;
    stat_t kg = {0, UINT64_MAX, 0}, sg = {0, UINT64_MAX, 0}, vf = {0, UINT64_MAX, 0};
    
    
    // Cache mogą wpływać na czas jaki zajmuje dostęp do pamięci, więc na wszelki należy je włączyć
    Xil_ICacheEnable();
    Xil_DCacheEnable();
    
    // Ten sam kontekst co w test_dilithium.c
    snprintf((char *)ctx, CTXLEN, "test_dilitium");
    
    // printf("CPU %llu Hz, timer %llu Hz\n", (unsigned long long)CPU_HZ, (unsigned long long)TIMER_HZ); 

    Xil_Out32(XPAR_GLOBAL_TMR_BASEADDR + 0x08, 0x1);

    prof_init();

    // Test ile tików odczytano w x cykli. Cykli cpu powinno być dwa razy więcej, bo timer używa zegara peryfierów, który jest dwa razy wolniejszy
    // uint64_t tk0 = ticks();
    // uint32_t cy0 = prof_cycles();
    // for (volatile int k = 0; k < 1000000; k++) ;
    // uint32_t cy1 = prof_cycles();
    // uint64_t tk1 = ticks();
    // printf("Test PMU: %lu cykli, %llu tików, stosunek %.3f\n",
    //        (unsigned long)(cy1 - cy0), (unsigned long long)(tk1 - tk0),
    //        (double)(cy1 - cy0) / (double)(tk1 - tk0));
    
    // test sprawdzający ile taktów zegara zajmuje pomiar czasu, obecny również wa test_speed.c
    uint64_t overhead = UINT64_MAX;
    for (int i = 0; i < 100; i++) {
        uint64_t a = ticks(), b = ticks();
        if (b - a < overhead) overhead = b - a;
    }

    if(hw_keccak_init()==-1)
        printf("Błąd inicjalizacji zegara");

    for (int i = 0; i < 100; i++)            // rozgrzewka
    keccak_permute_bench(kstate);

    t0 = ticks();
    for (int i = 0; i < NPERM; i++)
        keccak_permute_bench(kstate);
    uint64_t perm_ticks = ticks() - t0 - overhead;

    // printf("Keccak-f[1600]: %llu Cykli/permutacje\n",
    //    (unsigned long long)(ticks_to_cycles(perm_ticks) / NPERM));

    // Rozgrzewka dla zapełnienia cachy
    randombytes_reset();
    for (int i = 0; i < WARMUP; i++) {
        randombytes(m, MLEN);
        crypto_sign_keypair(pk, sk);
        crypto_sign(sm, &smlen, m, MLEN, ctx, CTXLEN, sk);
        ret = crypto_sign_open(m2, &mlen, sm, smlen, ctx, CTXLEN, pk);
        if (check_iteration(ret, smlen, mlen)) {
            printf("(Rozgrzewka, iteracja %d)\n", i);
            return -1;
        }
    }

    randombytes_reset();
    shake256_init(&hst);
    prof_reset();

    // Pętla pomiarowa
    for (int i = 0; i < NTESTS; i++) {
        randombytes(m, MLEN);

        prof_op = PROF_OP_KEYGEN;
        t0 = ticks();
        crypto_sign_keypair(pk, sk);
        stat_add(&kg, ticks() - t0 - overhead);

        prof_op = PROF_OP_SIGN;
        t0 = ticks();
        crypto_sign(sm, &smlen, m, MLEN, ctx, CTXLEN, sk);
        stat_add(&sg, ticks() - t0 - overhead);

        prof_op = PROF_OP_VERIFY;
        t0 = ticks();
        ret = crypto_sign_open(m2, &mlen, sm, smlen, ctx, CTXLEN, pk);
        stat_add(&vf, ticks() - t0 - overhead);

        // sprawdzenie poprawności
        if (check_iteration(ret, smlen, mlen)) {
            printf("(Pomiar, iteracja %d)\n", i);
            return -1;
        }

        // Do porównania 
        shake256_absorb(&hst, pk, CRYPTO_PUBLICKEYBYTES);
        shake256_absorb(&hst, sk, CRYPTO_SECRETKEYBYTES);
        shake256_absorb(&hst, sm, smlen);

        // Hearbeat co 100 iteracji
        if ((i + 1) % 100 == 0)
            printf("-");

    }

    printf("\n \n");

    // Skrót wszystkich kluczy i podpisów do porównania z tym uzyskanym w pl
    uint8_t hash[32];
    shake256_finalize(&hst);
    shake256_squeeze(hash, sizeof hash, &hst);
    printf("Skrot: ");
    for (size_t i = 0; i < sizeof hash; i++)
        printf("%02x", hash[i]);
    printf("\n");

    // Do możliwości porówniania czasów wykonania poszczególnych funkcji z poszczególnymi etapami
    uint64_t op_cycles[PROF_NOP] = {
        [PROF_OP_KEYGEN] = ticks_to_cycles(kg.sum),
        [PROF_OP_SIGN]   = ticks_to_cycles(sg.sum),
        [PROF_OP_VERIFY] = ticks_to_cycles(vf.sum),
    };

    for (int op = 0; op < PROF_NOP; op++) {
        printf(" ------------------------ %s ------------------------  \n", prof_op_names[op]);
        uint64_t assigned = 0;

        for (int i = 0; i < PROF_NCAT; i++) {
            const prof_slot_t *s = &prof_slots[op][i];
            if (s->calls == 0)                           // Dodane, bo w przypadku braku danych jest dzielenie przez 0
                continue;
            assigned += s->cycles;
            printf("\t Statystyki %s: \n \t \t %.1f wywołań na iterację, \n \t \t %llu zajętych cykli przez wywołanie, \n \t \t %.1f%% czasu operacji \n \n",
                prof_names[i] ? prof_names[i] : "?",
                (double)s->calls/NTESTS,
                (unsigned long long)s->cycles / s->calls,
                100 * (double)s->cycles / (double)op_cycles[op]);
        }

    printf("Nieprzypisane: %.1f%% czasu operacji\n\n",
        100.0 - 100.0 * (double)assigned / (double)op_cycles[op]);
}

    printf("Generacja Klucza avg %.2f us\n", ticks_to_us(kg.sum / NTESTS));
    printf("Podpis           avg %.2f us\n", ticks_to_us(sg.sum / NTESTS));
    printf("Weryfikacja      avg %.2f us\n", ticks_to_us(vf.sum / NTESTS));




    return 0;
}