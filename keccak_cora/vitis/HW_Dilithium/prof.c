#include <string.h>
#include "prof.h"

void prof_reset(void) {
    memset(prof_slots, 0, sizeof prof_slots);
}

void prof_init(void) {
    /*
    PMCR, główny włącznik, jego 4 najniższe bity oznaczają kolejne akcje
    - Włączenie PMU 
    - Zerowanie liczników zdarzeń (nie użwane, ale wyzerować można)
    - Zerowanie licznika cykli
    - Liczenie co 64 cykli (do dużych pomiarów, wyłączamy)
    */
    asm volatile ("MCR p15, 0, %0, c9, c12, 0\t\n" :: "r" (0x7u));
    // PMCNTENSET, włącznik poszczególnych liczników, dokładnie 31 bit włącza licznik cykli
    asm volatile ("MCR p15, 0, %0, c9, c12, 1\t\n" :: "r" (0x80000000u));
}

int prof_op;
prof_slot_t prof_slots[PROF_NOP][PROF_NCAT];