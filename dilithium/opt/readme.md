# Przeprowadzone zmiany

Dodano dwa parametry 
- rozrzut - testy są wykonywane kilkukrotnie
- przyśpieszenie - testy są porównywane z wynikami uzyskanymi uzyskanymi w modelu referencyjnym

## Inline
Podstawienie funkcji z reduce.c i rounding.c od razu do ich plików nagłówkowych z makrem inline static, dzięki czemu uzyskano bardzo niewielką, ale łatwą optymalizację:

| Wariant | Operacja | Średnia | Minimum | op/s | Rozrzut | Średnia `ref` | Rozrzut `ref` | Przyspieszenie |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Dilithium3 | KeyGen | 107.84 | 105.72 | 9273 | 0.2% | 123.28 | 24.7% | 1.14× |
| Dilithium3 | Sign | 418.92 | 165.71 | 2387 | 2.0% | 414.34 | 139.1% | 0.99× |
| Dilithium3 | Verify | 105.01 | 103.95 | 9523 | 0.3% | 114.71 | 3.0% | 1.09× |

