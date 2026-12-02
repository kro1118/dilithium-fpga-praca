#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include "xaxidma.h"        // Sterownik AXI DMA
#include "xparameters.h"    // XPAR_AXI_DMA_0_BASEADDR = 0x40400000
#include "xil_cache.h"
#include "xil_io.h"
#include "xiltimer.h"
#include "xtimer_config.h" 
#include "fips202.h"        // Do porównania

#define MAX_MSG_BYTES   2048
#define MAX_OUT_WORDS   128

static uint64_t txbuf[1 + MAX_MSG_BYTES / 8] __attribute__((aligned(64))); 
static uint64_t rxbuf[MAX_OUT_WORDS]         __attribute__((aligned(64))); 

static XAxiDma dma; // deklaracja dma

static const size_t test_lens[] = {
    0, 1, 3, 7, 8, 9,          // granice 64 bitowego słowa
    135, 136, 137,             // granica bloków SHAKE128/SHAKE256
    167, 168, 169,             
    272, 1000, 2000            // kilka bloków
};

static const size_t test_outs[] = { 8, 32, 136, 168, 840 };   // 840 B = ExpandA w Dilithium

static uint8_t test_msg[MAX_MSG_BYTES];
static uint8_t out_hw[MAX_OUT_WORDS * 8], out_sw[MAX_OUT_WORDS * 8];

static void dma_reset(void) {
    XAxiDma_Reset(&dma);
    while (!XAxiDma_ResetIsDone(&dma)) ;
    XAxiDma_IntrDisable(&dma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DEVICE_TO_DMA);
    XAxiDma_IntrDisable(&dma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DMA_TO_DEVICE);
}

static int hw_shake(int mode128, const uint8_t *msg, size_t mlen,
                    uint8_t *out, size_t out_bytes) {
                        
    size_t out_words = out_bytes / 8;
    txbuf[0] = (uint64_t)out_words | ((uint64_t)(mode128 & 1) << 16);  
    memcpy(&txbuf[1], msg, mlen);
    size_t tx_bytes = 8 + mlen;

    Xil_DCacheFlushRange((UINTPTR)txbuf, tx_bytes);     // Zaczytanie danych z cacha do ramu
    Xil_DCacheFlushRange((UINTPTR)rxbuf, out_bytes);
    
    // transfery
    if (XAxiDma_SimpleTransfer(&dma, (UINTPTR)rxbuf, out_bytes, XAXIDMA_DEVICE_TO_DMA) != XST_SUCCESS) return -1;
    if (XAxiDma_SimpleTransfer(&dma, (UINTPTR)txbuf, tx_bytes,  XAXIDMA_DMA_TO_DEVICE) != XST_SUCCESS) return -2;

    uint32_t guard = 0;
    while (XAxiDma_Busy(&dma, XAXIDMA_DMA_TO_DEVICE) || XAxiDma_Busy(&dma, XAXIDMA_DEVICE_TO_DMA)) {
        if (++guard > 10000000) return -3;   // prosty watchdog
    }

    Xil_DCacheInvalidateRange((UINTPTR)rxbuf, out_bytes);   // Zaczytanie danych z ramu do cacha
    memcpy(out, rxbuf, out_bytes);

    uint32_t got = XAxiDma_ReadReg(XPAR_AXI_DMA_0_BASEADDR, XAXIDMA_RX_OFFSET + XAXIDMA_BUFFLEN_OFFSET);
    if (got != out_bytes) { printf("wyslano %lu B zamiast %u B\n", (unsigned long)got, (unsigned)out_bytes); return -4; }

    return 0;
}

static void run_tests(void) {
    const size_t nlens = sizeof(test_lens) / sizeof(test_lens[0]);
    const size_t nouts = sizeof(test_outs) / sizeof(test_outs[0]);
    int pass = 0, total = 0;

    // testy dla obu trybów
    for (int mode128 = 0; mode128 <= 1; mode128++) {
        
        for (size_t li = 0; li < nlens; li++) {
            size_t len = test_lens[li];
            for (size_t i = 0; i < len; i++)
                test_msg[i] = (uint8_t)(i * 31 + len);

            for (size_t oi = 0; oi < nouts; oi++) {
                size_t out_len = test_outs[oi];
                total++;

                memset(out_hw, 0, out_len);
                
                // shake w PL
                int r = hw_shake(mode128, test_msg, len, out_hw, out_len);

                // shake w PS
                if (mode128) shake128(out_sw, out_len, test_msg, len);
                else         shake256(out_sw, out_len, test_msg, len);

                if (r != 0) {
                    printf("Błąd działania shake w PL: tryb: %s wiadomość: %u B wyjście: %u B: hw_shake = %d\n",
                           mode128 ? "SHAKE128" : "SHAKE256", (unsigned)len, (unsigned)out_len, r);
                    dma_reset();
                    continue;
                }
                if (memcmp(out_hw, out_sw, out_len) != 0) {
                    size_t k = 0;
                    while (out_hw[k] == out_sw[k]) k++;
                    printf("Bład w wyniku shake: tryb: %s wiadomość: %u B wyjście: %u B: pierwsza roznica w bajcie %u (hw %02x, sw %02x)\n",
                           mode128 ? "SHAKE128" : "SHAKE256", (unsigned)len, (unsigned)out_len,
                           (unsigned)k, out_hw[k], out_sw[k]);
                    continue;
                }
                pass++;
            }
        }
        
    }
    printf("Poprawne / Wszystkie : %d/%d\n", pass, total);
}

static int dma_init(void) {
    XAxiDma_Config *cfg = XAxiDma_LookupConfig(XPAR_AXI_DMA_0_BASEADDR);
    if (!cfg) return -1;
    if (XAxiDma_CfgInitialize(&dma, cfg) != XST_SUCCESS) return -1;
    if (XAxiDma_HasSg(&dma)) return -1;          // W block design podkreślono, że scatter gatther nie jest implementowant
 
    XAxiDma_IntrDisable(&dma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DEVICE_TO_DMA);
    XAxiDma_IntrDisable(&dma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DMA_TO_DEVICE);
    return 0;
}

/*
    Pomiar czasów
*/

#define CPU_HZ    ((uint64_t)XPAR_CPU_CORE_CLOCK_FREQ_HZ)
#define TIMER_HZ  ((uint64_t)COUNTS_PER_SECOND)
#define NBENCH    1000

static inline uint64_t ticks(void) {
    XTime t;
    XTime_GetTime(&t);
    return t;
}
static double ticks_to_us(uint64_t t) { return (double)t * 1e6 / TIMER_HZ; }

// Typowe wywołania SHAKE w Dilithium3 (tryb, długość wejścia, długość wyjścia)
typedef struct { const char *name; int mode128; size_t mlen; size_t out_len; } bench_case_t;
static const bench_case_t bench_cases[] = {
    { "ExpandA (rho||j||i)",     1,   34, 840 },
    { "ExpandMask (rho'||k)",    0,   66, 680 },
    { "ExpandS (rho'||k)",       0,   66, 136 },
    { "mu = H(tr||M')",          0,  139,  64 },
    { "c~ = H(mu||w1)",          0,  832,  48 },
    { "tr = H(pk)",              0, 1952,  64 },
};

static void run_bench(void) {
    const size_t ncases = sizeof(bench_cases) / sizeof(bench_cases[0]);

    printf("\n| %-22s | %11s | %11s | %11s | %9s | %8s |\n",
       "Wywolanie", "Wejscie [B]", "Wyjscie [B]", "PL+DMA [us]", "A9 [us]", "Przysp.");
    printf("|%s|%s:|%s:|%s:|%s:|%s:|\n",
       "------------------------", "------------", "------------",
       "------------", "----------", "---------");

    for (size_t c = 0; c < ncases; c++) {
        const bench_case_t *bc = &bench_cases[c];
        for (size_t i = 0; i < bc->mlen; i++)
            test_msg[i] = (uint8_t)(i * 31 + bc->mlen);

        // Rozgrzewka 
        for (int i = 0; i < 10; i++) {
            hw_shake(bc->mode128, test_msg, bc->mlen, out_hw, bc->out_len);
            if (bc->mode128) shake128(out_sw, bc->out_len, test_msg, bc->mlen);
            else             shake256(out_sw, bc->out_len, test_msg, bc->mlen);
        }

        // Całkowity koszt użycia hw_shake widziany przez program
        uint64_t t0 = ticks();
        for (int i = 0; i < NBENCH; i++)
            hw_shake(bc->mode128, test_msg, bc->mlen, out_hw, bc->out_len);
        uint64_t t_hw = ticks() - t0;

        // Całkowity czas jaki zajmuje wywołanie shake w PS
        t0 = ticks();
        for (int i = 0; i < NBENCH; i++) {
            if (bc->mode128) shake128(out_sw, bc->out_len, test_msg, bc->mlen);
            else             shake256(out_sw, bc->out_len, test_msg, bc->mlen);
        }
        uint64_t t_sw = ticks() - t0;

        // kontrola: ostatnie wyniki muszą się zgadzać
        const char *ok = memcmp(out_hw, out_sw, bc->out_len) ? "  Wyniki nie są ze sobą zgodne" : "";

        double us_hw = ticks_to_us(t_hw) / NBENCH;
        double us_sw = ticks_to_us(t_sw) / NBENCH;
        printf("| %-22s | %11u | %11u | %11.2f | %9.2f | %7.1fx |%s\n", bc->name,
       (unsigned)bc->mlen, (unsigned)bc->out_len, us_hw, us_sw, us_sw / us_hw, ok);
    }
}

int main(void) {
    Xil_ICacheEnable();
    Xil_DCacheEnable();
    Xil_Out32(XPAR_GLOBAL_TMR_BASEADDR + 0x08, 0x1);   // start globalnego timera

    if (dma_init()) {
        printf("Błąd inicjalizacji DMA\n");
        return -1;
    }
    printf("DMA działa poprawnie\n");
    run_tests();
    run_bench();
    printf("\n");    
}
