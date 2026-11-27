# FPGADilithium
Repozytorium pracy inżynierskiej obejmującej akcelerację algorytmu Dilithium na platformie FPGA, na podstawie kodu źródłowego twórców. Wspomniany kod źródłowy znajduje się w katalogu /dilithium. Dodatkowo, kod ten można stosunkowo łatwo zoptymalizować i kod po jego wstępnej obróbce znajduje się w katalogu /dilithium/opt.

## Wyniki testów
Poniżej znajdują się wyniki czasowe testów dilithium w wersji 3 przeprowadzonych na laptopie konsumenckim oraz płytce developerskiej FPGA Cora-z7 10.

Duża różnica między średnią a minimum dla `Sign` wynika z pętli odrzuceń (rejection sampling) – liczba iteracji jest losowa.

### Laptop – kod referencyjny (`dilithium/ref`)

| Parametr        | Wartość                                   |
|-----------------|-------------------------------------------|
| CPU             | AMD Ryzen 5 7535U      |
| System          | Debian 13, kernel 6.12              |
| Kompilator      | *np. gcc 14.2, `-O3 -fomit-frame-pointer`*|
| Tryb            | Dilithium3, podpis randomizowany          |
| Liczba prób     | 10 000                                    |

| Operacja | Średnia [µs] | Minimum [µs] | Przepustowość [op/s] |
|----------|-------------:|-------------:|---------------------:|
| KeyGen   |       132.20 |       112.15 |                7 564 |
| Sign     |       566.72 |       180.71 |                1 765 |
| Verify   |       129.82 |       110.64 |                7 703 |

| Operacja | Laptop ref [µs] | Laptop opt [µs] | Przysp. | Cora Z7 ref [µs] | Cora Z7 opt [µs] | Przysp. |
|----------|----------------:|----------------:|--------:|-----------------:|-----------------:|--------:|
| KeyGen   | 132.20          | –               | –       | –                | –                | –       |
| Sign     | 566.72          | –               | –       | –                | –                | –       |
| Verify   | 129.82          | –               | –       | –                | –                | –       |

