#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include "keccak.h"

#define SHAKE256_RATE 136

int main(int argc, char *argv[]) {
    struct ShakeContext ctx;
    unsigned char buffer[SHAKE256_RATE];
    size_t bytes_read;

    if (argc < 3) {
        fprintf(stderr, "Podano zbyt mało argumentów.\n"
                        "Użycie: %s <ścieżka do pliku> <długość outputu w bajtach>\n",
                argv[0]);
        return -1;
    }

    char *end;
    errno = 0;
    long len = strtol(argv[2], &end, 10);
    if (errno != 0 || end == argv[2] || *end != '\0' || len <= 0) {
        fprintf(stderr, "Długość outputu musi być dodatnią liczbą całkowitą.\n");
        return -1;
    }
    size_t out_len = (size_t)len;

    FILE *fp = fopen(argv[1], "rb");
    if (!fp) {
        perror(argv[1]);
        return -1;
    }

    unsigned char *output = malloc(out_len);
    if (!output) {
        fprintf(stderr, "Brak pamięci dla bufora wyjściowego.\n");
        fclose(fp);
        return -1;
    }

    // Czyszczenie pamięci dla przychodzących danych
    memset(&ctx, 0, sizeof(ctx));

    while ((bytes_read = fread(buffer, 1, sizeof(buffer), fp)) == sizeof(buffer))
        shake256_absorb(&ctx, buffer);

    if (ferror(fp)) {
        fprintf(stderr, "Błąd odczytu pliku: %s\n", argv[1]);
        free(output);
        fclose(fp);
        return -1;
    }
    fclose(fp);

    shake256_finalize(&ctx, buffer, bytes_read);
    shake256_squeeze(&ctx, output, out_len);

    for (size_t i = 0; i < out_len; i++)
        printf("%02x", output[i]);
    printf("\n");

    free(output);
    return 0;
}   