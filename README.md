# dilithium-fpga-praca
Repozytorium pracy inżynierskiej obejmującej akcelerację algorytmu Dilithium na platformie FPGA, na podstawie kodu źródłowego twórców. Wspomniany kod źródłowy znajduje się w katalogu [`/dilithium/ref`](dilithium/ref). Dodatkowo, kod ten można stosunkowo łatwo zoptymalizować i kod po jego wstępnej obróbce znajduje się w katalogu [`/dilithium/opt`](dilithium/opt). Prototypy modułu Keccak w C i SystemVerilogu znajdują się w katalogu [`/keccak`](keccak), a projekt Vitis z programami pomiarowymi dla płytki w katalogu [`/rawMicro`](rawMicro).

## Wyniki testów
Poniżej znajdują się wyniki czasowe testów dilithium w wersji 3 przeprowadzonych na laptopie konsumenckim oraz płytce developerskiej FPGA Cora-z7 10.

| Operacja | Laptop ref [µs] | Laptop opt [µs] | Przysp. | Cora Z7 ref [µs] | Cora Z7 opt [µs] | Przysp. |
|----------|----------------:|----------------:|--------:|-----------------:|-----------------:|--------:|
| KeyGen   | 116.74          | 100.32          | 1.16×   | 4340.47          | 4063.42          | 1.07×   |
| Sign     | 498.52          | 331.15          | 1.51×   | 14154.26         | 13277.11         | 1.07×   |
| Verify   | 114.85          | 97.44           | 1.18×   | 4439.21          | 4144.54          | 1.07×   |

### Laptop (`dilithium/ref`)

Poniżej można zauważyć wyniki testów przeprowadzonych na laptopie, o specyfikacji przedstawionej w tabeli poniżej. Pomiary wykonano skryptem [`dilithium/bench.sh`](dilithium/bench.sh).

| Parametr        | Wartość                                   |
|-----------------|-------------------------------------------|
| CPU             | AMD Ryzen 5 7535U                         |
| System          | Debian 13, kernel 6.12                    |
| Kompilator      | GCC 14.2, `-O3 -fomit-frame-pointer`      |
| Tryb            | Dilithium3, podpis randomizowany          |
| Liczba prób     | 10 000                                    |

Wyniki dla kodu referencyjnego:

| Operacja | Średnia [µs] | Przepustowość [op/s] |
|----------|-------------:|---------------------:|
| KeyGen   |       116.74 |                8 566 |
| Sign     |       498.52 |                2 006 |
| Verify   |       114.85 |                8 707 |

Kod referencyjny jest nieoptymalny, o czym pisali również jego autorzy, więc dokonano niewielkich zmian na jego kopii przechowywanej w katalogu [`/dilithium/opt`](dilithium/opt) (opis zmian: [`dilithium/opt/readme.md`](dilithium/opt/readme.md)). Finalnie osiągnięto następujące przyspieszenie:

| Wariant | Operacja | Średnia | Minimum | op/s | Średnia `ref` | Przyspieszenie |
|---|---|---:|---:|---:|---:|---:|
| Dilithium3 | KeyGen | 100.32 | 98.50 | 9968 | 116.74 | 1.16× |
| Dilithium3 | Sign | 331.15 | 122.06 | 3020 | 498.52 | 1.51× |
| Dilithium3 | Verify | 97.44 | 95.76 | 10263 | 114.85 | 1.18× |

### Cora z7-10 (tryb bare-metal)

Kod referencyjny uruchomiono na płytce developerskiej Cora z7-10 o parametrach widocznych poniżej, za pomocą oprogramowania Vitis i Vivado (program pomiarowy: [`rawMicro/bench_opt/src/main.c`](rawMicro/bench_opt/src/main.c)):

| Parametr        | Wartość                                              |
|-----------------|------------------------------------------------------|
| Procesor        | ARM Cortex-A9, 650 MHz (Zynq-7000 XC7Z010)           |
| Kompilator      | `arm-none-eabi-gcc` 13.3, `-O3 -mfpu=neon`           |
| Tryb            | Dilithium3, podpis randomizowany                     |
| Liczba prób     | 1 000                                                |

Aktualnie osiągnięto przyspieszenie:

| Operacja | `ref` [µs] | `opt` [µs] | `opt` [cykle] | Przyspieszenie |
|----------|-----------:|-----------:|--------------:|---------------:|
| KeyGen   | 4340.47    | 4063.42    | 2 641 224     | 1.07×          |
| Sign     | 14154.26   | 13277.11   | 8 630 122     | 1.07×          |
| Verify   | 4439.21    | 4144.54    | 2 693 951     | 1.07×          |

Głównym powodem znacznie mniejszego przyspieszenia jest fakt, że w zmianach w optymalizacji pominięto na razie keccak, bo będzie on w całości implementowany w PL, a z obserwacji ilości wywołań i tego ile zajmuje keccak na mikroprocesorze (10 927 cykli na jedną permutację) w porównaniu z czasem całkowitym wynika, że ma on znacznie większy udział w przetwarzaniu algorytmu:

| Operacja | Permutacje keccak | Udział keccaka w czasie |
|----------|------------------:|------------------------:|
| KeyGen   | 188.2             | 78%                     |
| Sign     | 316.2             | 40%                     |
| Verify   | 175.0             | 71%                     |

## Kolejne kroki
 - Napisanie w cocotb bardziej porządnego testbencha
 - Zaimplementowanie keccaka w PL z DMA (i bez DMA, dla pomiarów)
 - Sprawdzenie ile zajmują inne ważne funkcje, takie jak NTT lub Redukcja Montgomerego, na mikroprocesorze
