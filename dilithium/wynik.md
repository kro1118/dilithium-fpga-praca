## Wyniki: `opt` vs `ref` (2026-12-04 14:38)

| Parametr | Wartość |
|---|---|
| Commit | `7ca57a1` |
| CPU | AMD Ryzen 5 7535U with Radeon Graphics (12 rdz.) |
| Architektura | x86_64 |
| System | Linux 6.12.117+deb13-amd64 |
| Kompilator | cc (Debian 14.2.0-19) 14.2.0 |
| CFLAGS | `-Wall -Wextra -Wpedantic -Wmissing-prototypes -Wredundant-decls -Wshadow -Wvla -Wpointer-arith -O3 -fomit-frame-pointer` |
| Governor / boost | performance / włączony |
| Przypięcie do rdzenia | tak (rdzeń 11) |
| Próby na uruchomienie | `opt`: 10000, `ref`: 10000 |
| Uruchomienia na pomiar | 5 |

### Poprawność

| Wariant | `opt` test_vectors | `opt` test_dilithium | `ref` test_vectors | `ref` test_dilithium |
|---|:---:|:---:|:---:|:---:|
| Dilithium3 | ✅ | ✅ | ✅ | ✅ |

### Czasy wykonania [µs]

Średnia = najlepsza ze średnich z 5 uruchomień, minimum = najszybsze pojedyncze wykonanie,
rozrzut = różnica między najgorszą a najlepszą średnią. Duży rozrzut oznacza zaszumiony pomiar.

| Wariant | Operacja | Średnia | Minimum | op/s | Rozrzut | Średnia `ref` | Rozrzut `ref` | Przyspieszenie |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Dilithium3 | KeyGen | 101.36 | 99.26 | 9866 | 0.3% | 118.00 | 2.5% | 1.16× |
| Dilithium3 | Sign | 333.54 | 122.82 | 2998 | 1.9% | 502.31 | 2.3% | 1.51× |
| Dilithium3 | Verify | 98.51 | 96.42 | 10151 | 0.2% | 116.10 | 2.6% | 1.18× |

### Rozmiary [B]

| Wariant | Klucz publiczny | Klucz prywatny | Podpis |
|---|---:|---:|---:|
| Dilithium3 | 1952 | 4032 | 3309 |

## Wyniki: Cora Z7-10 (2026-12-04 14:39)

| Parametr    | Wartość                                           |
| ----------- | ------------------------------------------------- |
| Commit      | `7ca57a1` + niezacommitowane zmiany               |
| Płytka      | Cora Z7-10 (XC7Z010), Cortex-A9 650 MHz           |
| Keccak w PL | `Keccak1600.sv` przez AXI DMA (`keccak_cora.bit`) |
| Kompilator  | arm-xilinx-eabi-gcc.real (GCC) 13.3.0             |
| Port UART   | `/dev/ttyUSB1`                                    |

### Poprawność

Weryfikacja: każdy podpis sprawdzony w aplikacji (`crypto_sign_open` + porównanie wiadomości).
Skrót: SHAKE256 z kluczy i podpisów wszystkich iteracji; zgodny ze skrótem `ref` oznacza
identyczne wyniki bit w bit (wszystkie aplikacje mają ten sam deterministyczny generator).

| Aplikacja           |  Iteracje | Weryfikacja | Skrót wyników                 |
| ------------------- | --------: | :---------: | ----------------------------- |
| `ref` (PS)          | 1000/1000 |     ✅      | `34e0cf4610c0f101…` (wzorzec) |
| `opt` (PS)          | 1000/1000 |     ✅      | ✅ zgodny z `ref`             |
| `opt` + Keccak w PL | 1000/1000 |     ✅      | ✅ zgodny z `ref`             |

### Czasy wykonania [µs]

Cora: średnia z wszystkich iteracji jednego uruchomienia.
Laptop: najlepsza średnia z `bench.sh` (kolumna pusta, gdy nie mierzono `ref`).

| Operacja | Laptop `ref` | Cora `ref` | Cora `opt` | Cora `opt` + Keccak w PL | PL vs Cora `opt` | PL vs Cora `ref` |
| -------- | -----------: | ---------: | ---------: | -----------------------: | ---------------: | ---------------: |
| KeyGen   |       118.00 |    4346.92 |    4064.36 |                  1266.82 |            3.21× |            3.43× |
| Sign     |       502.31 |   14157.86 |   13274.97 |                  8472.64 |            1.57× |            1.67× |
| Verify   |       116.10 |    4443.27 |    4145.04 |                  1505.94 |            2.75× |            2.95× |

Keccak-f[1600] na PS: 10927 cykli/permutację.
