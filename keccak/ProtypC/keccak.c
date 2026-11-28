#include <string.h>
#include "keccak.h"

static inline uint64_t rot64 (uint64_t vector, uint64_t rotation_value) {
    if (rotation_value == 0) 
        return vector;
    else
        return (vector << rotation_value) | (vector >> (64 - rotation_value));
}

//  Tablica stałych dla kroku rho, dla celów prostego kodu wartości z książki zostały zmienione na % 64
static const uint8_t RHO [5] [5] = {
    { 0,  1, 62, 28, 27},
    {36, 44,  6, 55, 20},
    { 3, 10, 43, 25, 39},
    {41, 45, 15, 21,  8},
    {18,  2, 61, 56, 14}
};

// Tablica stałych dla kroku iota
static const uint64_t RC[24] ={
    0x0000000000000001ULL,
    0x0000000000008082ULL,
    0x800000000000808AULL,
    0x8000000080008000ULL,
    0x000000000000808BULL,
    0x0000000080000001ULL,
    0x8000000080008081ULL,
    0x8000000000008009ULL,
    0x000000000000008AULL,
    0x0000000000000088ULL,
    0x0000000080008009ULL,
    0x000000008000000AULL,
    0x000000008000808BULL,
    0x800000000000008BULL,
    0x8000000000008089ULL,
    0x8000000000008003ULL,
    0x8000000000008002ULL,
    0x8000000000000080ULL,
    0x000000000000800AULL,
    0x800000008000000AULL,
    0x8000000080008081ULL,
    0x8000000000008080ULL,
    0x0000000080000001ULL,
    0x8000000080008008ULL
};

/*
    Krok θ. 
    Operacja xor jest wykonywana dla każdego bitu, ze wszystkimi bitami kolumny po lewej, tylnej kolumny po prawej oraz aktualną wartością.
    Dla zoptymalizowania tę operację wykonuje się na całym wierszu jednocześnie. Wzięte bezpośrednio z dokumentacji.
*/

void theta (ShakeContext *ctx) {

    uint64_t C[5];
    uint64_t D[5];

    for (int x = 0; x < 5; x++) {
        C[x] = ctx->lines[x] ^ ctx->lines[x + 5] ^ ctx->lines[x + 10] ^ ctx->lines[x + 15] ^ ctx->lines[x + 20];
    }

    for (int x = 0; x < 5; x++) {
        D[x] = C[(x+4)%5] ^ rot64(C[(x+1)%5],1);    
    }

    for (int x = 0; x < 5; x++) {
        for (int y = 0; y < 5; y++) {
            ctx->lines[x+5*y] ^= D[x];
        }
    }

}
/*
    Kroki ρ, π i χ. Stanowią połączenie rotacji i zamiany miejsc poszczególnych bitów. Zostały tutaj zaimplementowane razem, ponieważ pi i rho były
    łatwe do wykonania (w jednej linii). Natomiast poprzez zaimplementowanie tutaj chi (które zmienia w trakcie działania odczytywane przez nie
    później wartości) i buforu B uniknięto potrzeby zapisywania danych w globalnej zmiennej.
*/
void ropcio (ShakeContext *ctx) { //rho_pi_chi

    uint64_t B [5] [5];

    // Połączenie kroków rho i pi
    for (int x = 0; x < 5; x++) {
        for (int y = 0; y < 5; y++) {
            B[(2*x+3*y)%5][y] = rot64(ctx->lines[x + 5 * y], RHO[y][x]);
        }
    }

    // Krok chi
    for (int x = 0; x < 5; x++) {
        for (int y = 0; y < 5; y++) {
            ctx->lines[x + 5 * y] = B[y][x] ^ ((~B[y][(x+1)%5])&B[y][(x+2)%5]);
        }
    }
}


// Krok ι. Do jednego wiersza ([0][0]) dodawana jest ztablicowana stała 
static inline void iota (ShakeContext *ctx, int round) {
    ctx->lines[0] ^= RC[round];
}

void keccak1600 (ShakeContext *ctx) {
    for( int i = 0; i < 24; i++) {
        theta(ctx);
        ropcio(ctx);
        iota(ctx, i);
    }
}

void shake256_absorb(ShakeContext *ctx, unsigned char buffer []) {

    uint64_t word;

    // Przypisanie pierwszych 17 64-bitowych słów do danych kontekstu
    for (int i = 0; i < 17; i++) {
        // Przypisanie 8 bajtów z bufora do zmiennej, bo xor wykonuje się na 64 bitowych rejestrach
        memcpy(&word, buffer + (i * 8), sizeof(word));
        ctx->lines[i] ^= word;
    }
    keccak1600(ctx);
}

// Dodanie suffiksu i paddingu
void shake256_finalize(ShakeContext *ctx, unsigned char buffer [], size_t bytes_read) {

    // Zerowanie bajtów nie użytych podczas ostatniego zapisu
    memset(buffer + bytes_read, 0, 136 - bytes_read);

    /*
        Konstrukcja dopełnienia w SHAKE256 to ciąg:
            0b1111, 0b10*1
        gdzie * oznacza dopełnienie zerami aż do uzyskania wielokrotności 136 bajtów.
        (Należy pamiętać o Litte Endian (zakłąda się że platforma domyślnie obsługuje taki format)
        przy zapisywaniu tego do rejestru)
    */

    buffer[bytes_read] ^= 0x1F;
    buffer[135]        ^= 0x80;

    shake256_absorb(ctx, buffer);
}

void shake256_squeeze(ShakeContext *ctx, unsigned char output [], size_t bytes_to_show) {

    size_t bytes_shown = bytes_to_show;

    while (bytes_shown > 0) {
        if (bytes_shown >= 136) {
            memcpy(output, ctx->lines, 136);
            keccak1600(ctx);
            output += 136;
            bytes_shown -= 136;
        } else {
            memcpy(output, ctx->lines, bytes_shown);
            bytes_shown = 0;
        }
    }
}
