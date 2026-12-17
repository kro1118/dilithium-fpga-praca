
#include <string.h>
#include <stdio.h>
#include "xaxidma.h" // Sterownik DMA
#include "xparameters.h" // Dla BASEADDR
#include "xil_cache.h" // dla flush i invalidate
#include "fips202.h" // Dla stałych
#include "hw_fips202.h" 
#include "prof.h"

#define HW_MAX_OUT 2048

#define MOD_128 1
#define MOD_256 0

static uint64_t txbuf[1 + HW_MAX_IN / 8] __attribute__((aligned(64))); 
static uint64_t rxbuf[HW_MAX_OUT / 8]    __attribute__((aligned(64))); 

static XAxiDma dma; // deklaracja dma

__attribute__((noreturn)) static void critical_error(const char * error)  {
    printf("[hw_fatal] BŁĄD: %s \n", error);
    while (1) ;
} 

int hw_keccak_init(void) {
    XAxiDma_Config *cfg = XAxiDma_LookupConfig(XPAR_AXI_DMA_0_BASEADDR);
    if (!cfg) return -1;
    if (XAxiDma_CfgInitialize(&dma, cfg) != XST_SUCCESS) return -1;
    if (XAxiDma_HasSg(&dma)) return -1;          // W block design podkreślono, że scatter gatther nie jest implementowane
 
    XAxiDma_IntrDisable(&dma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DEVICE_TO_DMA);
    XAxiDma_IntrDisable(&dma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DMA_TO_DEVICE);
    return 0;
}

static void hw_state_init(hw_keccak_state *state, uint8_t mode) {
    state->mode = mode;
    state->input_length = 0;
    state->output_counter = 0;
}

static void hw_run(int mode128, const uint8_t *msg, size_t mlen,
                    size_t out_bytes) {

    uint32_t t0 = prof_cycles();
    
    if (mlen > HW_MAX_IN || out_bytes == 0 || out_bytes > HW_MAX_OUT || (out_bytes % 8) != 0) {
        printf("mlen = %u, out_bytes = %u\n", (unsigned)mlen, (unsigned)out_bytes);
        critical_error("złe argumenty hw_run");
    }

    size_t out_words = out_bytes / 8;
    txbuf[0] = (uint64_t)out_words | ((uint64_t)(mode128 & 1) << 16);  
    memcpy(&txbuf[1], msg, mlen);
    size_t tx_bytes = 8 + mlen;

    Xil_DCacheFlushRange((UINTPTR)txbuf, tx_bytes);     // Zaczytanie danych z cacha do ramu
    Xil_DCacheFlushRange((UINTPTR)rxbuf, out_bytes);

    prof_add(PROF_PL_PREP, t0);
    t0 = prof_cycles();

    // transfery
    if (XAxiDma_SimpleTransfer(&dma, (UINTPTR)rxbuf, out_bytes, XAXIDMA_DEVICE_TO_DMA) != XST_SUCCESS) critical_error("start S2MM");
    if (XAxiDma_SimpleTransfer(&dma, (UINTPTR)txbuf, tx_bytes,  XAXIDMA_DMA_TO_DEVICE) != XST_SUCCESS) critical_error("start MM2S");

    uint32_t guard = 0;
    while (XAxiDma_Busy(&dma, XAXIDMA_DMA_TO_DEVICE) || XAxiDma_Busy(&dma, XAXIDMA_DEVICE_TO_DMA)) {
        if (++guard > 10000000) critical_error("timeout DMA");   // prosty watchdog
    }


    prof_add(PROF_PL_DMA, t0);
    t0 = prof_cycles();

    Xil_DCacheInvalidateRange((UINTPTR)rxbuf, out_bytes);   // Zaczytanie danych z ramu do cacha

    uint32_t got = XAxiDma_ReadReg(XPAR_AXI_DMA_0_BASEADDR, XAXIDMA_RX_OFFSET + XAXIDMA_BUFFLEN_OFFSET);
    if (got != out_bytes) { printf("got: %u, out_bytes: %u \n", (unsigned) got , (unsigned) out_bytes); critical_error("zła dlugosc S2MM"); }

    prof_add(PROF_PL_RECV, t0);
}

static void hw_state_squeeze(uint8_t * out, size_t outlen, hw_keccak_state *state) {
    if (outlen == 0)
        return;
    size_t end_of_out = state -> output_counter + outlen;
    size_t round_end = (end_of_out + 7) / 8 * 8;
    hw_run(state -> mode, state -> buffer, state -> input_length, round_end);
    memcpy(out, (const uint8_t *)rxbuf + state -> output_counter, outlen);
    state -> output_counter = end_of_out;
} 

static void hw_state_absorb(hw_keccak_state *state, const uint8_t *in, size_t inlen){
    if (inlen > HW_MAX_IN - state -> input_length)
        critical_error("Przekroczono limit danych wejściowych");
    if (state -> output_counter > 0)
        critical_error("Wywłoanie absorpcji tuż po squeeze");
    memcpy(state->buffer + state->input_length, in, inlen);
    state -> input_length += inlen;
}

static void hw_oneshot(uint8_t mode, uint8_t *out, size_t outlen, const uint8_t *in, size_t inlen){
    if (outlen == 0)
        return;
    size_t outlen_round = (outlen+7)/8*8;
    hw_run(mode, in, inlen, outlen_round);
    memcpy(out, rxbuf, outlen);
}

/*
    Maski, umożliwiające łatwą podmianę wywołań w main
*/
void hw_shake256_init(hw_keccak_state *state){
    hw_state_init(state, MOD_256);
}

void hw_shake256_absorb(hw_keccak_state *state, const uint8_t *in, size_t inlen){
    hw_state_absorb(state, in, inlen);
}

void hw_shake256_finalize(hw_keccak_state *state) {
    (void)state;
}

void hw_shake256_squeeze(uint8_t *out, size_t outlen, hw_keccak_state *state){
    hw_state_squeeze(out, outlen, state);
}

void hw_shake256_squeezeblocks(uint8_t *out, size_t nblocks, hw_keccak_state *state){
    hw_state_squeeze(out, nblocks*SHAKE256_RATE, state);
}

void hw_shake256(uint8_t *out, size_t outlen, const uint8_t *in, size_t inlen){
    hw_oneshot(MOD_256, out, outlen, in, inlen);
}

void hw_shake128_init(hw_keccak_state *state){
    hw_state_init(state, MOD_128);
}

void hw_shake128_absorb(hw_keccak_state *state, const uint8_t *in, size_t inlen){
    hw_state_absorb(state, in, inlen);
}

void hw_shake128_finalize(hw_keccak_state *state){
    (void)state;
}
void hw_shake128_squeeze(uint8_t *out, size_t outlen, hw_keccak_state *state){
    hw_state_squeeze(out, outlen, state);
}

void hw_shake128_squeezeblocks(uint8_t *out, size_t nblocks, hw_keccak_state *state){
    hw_state_squeeze(out, nblocks*SHAKE128_RATE, state);
}

void hw_shake128(uint8_t *out, size_t outlen, const uint8_t *in, size_t inlen){
    hw_oneshot(MOD_128, out, outlen, in, inlen);
}