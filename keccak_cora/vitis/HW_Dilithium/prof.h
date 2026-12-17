#ifndef PROF_H
#define PROF_H

#include <stdint.h>

void prof_init(void);
void prof_reset(void);

static inline uint32_t prof_cycles(void) {
    uint32_t c;
    __asm__ volatile ("mrc p15, 0, %0, c9, c13, 0" : "=r"(c)); //adres rejestru z cyklami zegara z koprocesora systemowego C15, wzięty z dokumentacji ARM
    return c;
}

// Jakie funkcje są mierzone
enum {
    PROF_NTT,
    PROF_INV_NTT,
    PROF_MULTIPLICATION_NTT,
    PROF_MUL_C,        
    PROF_EXPAND_A,     
    PROF_EXPAND_S,     
    PROF_EXPAND_MASK,  
    PROF_CHALLENGE,    
    PROF_PL_PREP,      
    PROF_PL_DMA,       
    PROF_PL_RECV,      
    PROF_RNG, 
    PROF_NCAT   // Wygodne do sprawdzania z ilu funkcji korzystamy
};

extern int prof_op;

// Struct do przechowywania danych o liczbe wywołań i cykli zajętych przez funkcję
typedef struct {
    uint64_t cycles;
    uint32_t calls;
} prof_slot_t;

extern prof_slot_t prof_slots[PROF_NCAT];

static inline void prof_add(int cat, uint32_t t0) {
    prof_slots[cat].cycles += (uint32_t)(prof_cycles() - t0);
    prof_slots[cat].calls++;
}   

#endif
