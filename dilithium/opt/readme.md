# Przeprowadzone zmiany

Dodano dwa parametry 
- rozrzut - testy są wykonywane kilkukrotnie
- przyśpieszenie - testy są porównywane z wynikami uzyskanymi uzyskanymi w modelu referencyjnym

## Inline
Podstawienie funkcji z reduce.c i rounding.c od razu do ich plików nagłówkowych z makrem inline static, dzięki czemu uzyskano bardzo niewielką, ale łatwą optymalizację:

| Wariant | Operacja | Średnia | Minimum | op/s | Rozrzut | Średnia `ref` | Rozrzut `ref` | Przyspieszenie |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Dilithium3 | KeyGen | 108.73 | 106.58 | 9197 | 1.9% | 117.15 | 4.0% | 1.08× |
| Dilithium3 | Sign | 423.50 | 165.75 | 2361 | 3.3% | 495.01 | 4.7% | 1.17× |
| Dilithium3 | Verify | 105.71 | 104.10 | 9460 | 2.0% | 115.20 | 4.4% | 1.09× |

## Leniwa redukcja
Zoptymalizowano mnożenie wektorów w funkcji polyvecl_pointwise_acc_montgomery() w pliku polyvec.c. Przyśpiesza to obliczenia i sprawia, że wywołania polyveck_reduce przestają być potrzebne

| Wariant | Operacja | Średnia | Minimum | op/s | Rozrzut | Średnia `ref` | Rozrzut `ref` | Przyspieszenie |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Dilithium3 | KeyGen | 101.14 | 99.31 | 9887 | 0.1% | 116.51 | 0.2% | 1.15× |
| Dilithium3 | Sign | 389.43 | 158.99 | 2568 | 1.2% | 490.40 | 2.9% | 1.26× |
| Dilithium3 | Verify | 98.56 | 97.32 | 10146 | 0.3% | 114.59 | 0.2% | 1.16× |

## Wliczenie f w ostatnią warstwę invntt_tomont
Zmieniono liczbę powtórzeń w funkcji invntt_tomont(), i zmodyfikowano ostatnie powtórzenie, sprawiając, podczas jego trwania każdy element wczytywany i zapisywany jest raz, a nie dwa razy

| Wariant | Operacja | Średnia | Minimum | op/s | Rozrzut | Średnia `ref` | Rozrzut `ref` | Przyspieszenie |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Dilithium3 | KeyGen | 102.62 | 98.96 | 9745 | 2.5% | 119.90 | 1.1% | 1.17× |
| Dilithium3 | Sign | 380.87 | 155.27 | 2626 | 1.7% | 510.06 | 1.9% | 1.34× |
| Dilithium3 | Verify | 99.72 | 96.70 | 10028 | 0.5% | 118.02 | 1.1% | 1.18× |