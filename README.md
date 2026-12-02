# dilithium-fpga-praca
Repozytorium pracy inżynierskiej obejmującej akcelerację algorytmu Dilithium na platformie FPGA, na podstawie kodu źródłowego twórców. Wspomniany kod źródłowy (repozytorium [pq-crystals/dilithium](https://github.com/pq-crystals/dilithium)) znajduje się w katalogu [`/dilithium`](dilithium). Dodano do niego jedynie pomiar czasu w teście [`dilithium/ref/test/test_dilithium.c`](dilithium/ref/test/test_dilithium.c) oraz skrypt testujący [`dilithium/bench.sh`](dilithium/bench.sh). Dodatkowo, kod ten można stosunkowo łatwo zoptymalizować i kod po jego wstępnej obróbce znajduje się w katalogu [`/dilithium/opt`](dilithium/opt). Prototypy modułu Keccak w C i SystemVerilogu znajdują się w katalogu [`/keccak`](keccak), projekt Vitis z programami pomiarowymi dla mikroprocesora w katalogu [`/rawMicro`](rawMicro), a projekt Vivado z modułem Keccak w PL wraz z aplikacją testową w katalogu [`/keccak_cora`](keccak_cora).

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

### Cora z7-10 (w całości na PS)

Kod referencyjny uruchomiono na płytce developerskiej Cora z7-10 o parametrach widocznych poniżej, za pomocą oprogramowania Vitis i Vivado (program pomiarowy: [`rawMicro/bench_opt/src/main.c`](rawMicro/bench_opt/src/main.c)):

| Parametr        | Wartość                                              |
|-----------------|------------------------------------------------------|
| Procesor        | ARM Cortex-A9, 650 MHz (Zynq-7000 XC7Z010)           |
| Kompilator      | `arm-none-eabi-gcc` 13.3, `-O3 -mfpu=neon`           |
| Tryb            | Dilithium3, podpis randomizowany                     |
| Liczba prób     | 1 000                                                |

Aktualnie tylko przy wykorzystaniu PS osiągnięto przyspieszenie:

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

### Cora z7-10 (keccak na PL)

Na skutek prac nad algorytmem wytypowano algorytm keccak jako ten o niewątpliwie największym wpływie na czas działania algorytmu, zwłaszcza na mikroprocesorze ARM Cortex-A9. Następnie napisano go od podstaw w SystemVerilog ([`Keccak1600.sv`](keccak/PrototypVerilog/Modul/Keccak1600.sv)), w konfiguracji z całkowicie rozwiniętą w logice kombinacyjnej rundą. Po dodaniu wrappera w języku Verilog ([`Keccak_wrapper.v`](keccak/PrototypVerilog/Modul/Keccak_wrapper.v), Vivado wymaga, żeby wrapper był napisany w Verilogu lub VHDL), dodano w block design odpowiednio skonfigurowane DMA. Następnie wygenerowano bitstream i utworzono platformę i aplikację ([`keccak_dma_test/src/main.c`](keccak_cora/vitis/keccak_dma_test/src/main.c)) do pomiaru czasu wykonywania keccaka w PL w porównaniu z keccakiem w PS. Poprawność wyników z PL sprawdzono względem `fips202.c` z kodu referencyjnego (SHAKE128 i SHAKE256, wiadomości 0–2000 B, wyjście 8–840 B) – wszystkie zgodne. Otrzymano następujące wyniki:

| Wywolanie              | Wejscie [B] | Wyjscie [B] | PL+DMA [us] |   A9 [us] |  Przysp. |
|------------------------|------------:|------------:|------------:|----------:|---------:|
| ExpandA (rho j i)      |          34 |         840 |       11.61 |     86.84 |     7.5x |
| ExpandMask (rho' k)    |          66 |         680 |       10.89 |     86.95 |     8.0x |
| ExpandS (rho' k)       |          66 |         136 |        6.33 |     18.47 |     2.9x |
| mu = H(tr M')          |         139 |          64 |        5.96 |     35.48 |     5.9x |
| c~ = H(mu w1)          |         832 |          48 |       10.70 |    121.40 |    11.3x |
| tr = H(pk)             |        1952 |          64 |       17.86 |    259.80 |    14.5x |


## Kolejne kroki
 - Napisanie w cocotb bardziej porządnego testbencha
 - Podpięcie keccaka w PL do Dilithium i pomiar czasu całych operacji (KeyGen, Sign, Verify)
 - Pomiar keccaka w PL bez DMA (dla porównania narzutu komunikacji)
 - Sprawdzenie ile zajmują inne ciężkie obliczeniowo funkcje, takie jak NTT lub Redukcja Montgomerego, na mikroprocesorze
