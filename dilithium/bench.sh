#!/bin/sh
# Testy poprawności i wydajności Dilithium z raportem w Markdown.
#
# Użycie:
#   ./bench.sh <katalog> [katalog_bazowy] [--add-hw]
#   ./bench.sh --add-hw
#
# Przykłady:
#   ./bench.sh opt                  # wyniki dla opt
#   ./bench.sh opt ref              # wyniki dla opt + porównanie z ref
#   ./bench.sh opt ref > wynik.md   # raport do pliku (postęp idzie na stderr)
#   ./bench.sh opt ref --add-hw     # + pomiar na Corze: ref, opt i opt z Keccakiem w PL
#   ./bench.sh --add-hw             # tylko pomiar na Corze (szczegóły: bench_cora.sh)
#
# Zmienne środowiskowe:
#   MODES="3"       które warianty Dilithium testować (domyślnie tylko 3, np. MODES="2 3 5")
#   REPEAT=5        ile razy uruchomić każdy benchmark (bierzemy najlepszą średnią)
#   CC, CFLAGS      przekazywane do make (np. przy kompilacji skrośnej)
#   PIN_CPU=n       rdzeń, do którego przypiąć benchmark (domyślnie ostatni)
#   NO_PIN=1        nie przypinaj benchmarku do rdzenia (taskset)
#
# Kod wyjścia: 0 gdy wszystkie testy poprawności przeszły, 1 w przeciwnym razie.

set -eu

ROOT=$(cd "$(dirname "$0")" && pwd)
MODES=${MODES:-3}
REPEAT=${REPEAT:-5}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

FAILED=0

log() { printf '%s\n' "$*" >&2; }

usage() {
  sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

# --add-hw może stać w dowolnym miejscu; reszta argumentów to katalogi.
ADD_HW=0
for a do
  shift
  case $a in
    --add-hw) ADD_HW=1 ;;
    -*) usage ;;
    *) set -- "$@" "$a" ;;
  esac
done

if [ $# -eq 0 ] && [ "$ADD_HW" -eq 1 ]; then
  exec "$ROOT/bench_cora.sh"
fi

[ $# -ge 1 ] && [ $# -le 2 ] || usage
DIR=$1
BASE=${2:-}
DIRS="$DIR $BASE"

for d in $DIRS; do
  [ -f "$ROOT/$d/Makefile" ] || { log "Brak katalogu z Makefile: $ROOT/$d"; exit 2; }
done

if [ -z "${NO_PIN:-}" ] && command -v taskset >/dev/null 2>&1; then
  # Rdzeń 0 zwykle obsługuje najwięcej przerwań, więc domyślnie bierzemy ostatni.
  PIN_CPU=${PIN_CPU:-$(( $(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1) - 1 ))}
  RUN="taskset -c $PIN_CPU"
  PIN_INFO="tak (rdzeń $PIN_CPU)"
else
  RUN=""
  PIN_INFO="nie"
fi

GOVERNOR=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo "?")
BOOST=$(cat /sys/devices/system/cpu/cpufreq/boost 2>/dev/null || echo "?")
case "$BOOST" in 1) BOOST="włączony" ;; 0) BOOST="wyłączony" ;; esac

# --- budowanie --------------------------------------------------------------

build() { # $1 = katalog
  log "[$1] make clean + budowanie (tryby: $MODES)"
  make -C "$ROOT/$1" clean >/dev/null 2>&1 || true
  targets=""
  for m in $MODES; do
    targets="$targets test/test_vectors$m test/test_dilithium$m"
  done
  # shellcheck disable=SC2086
  if ! make -C "$ROOT/$1" $targets >"$TMP/build_$1.log" 2>&1; then
    log "[$1] BŁĄD kompilacji:"
    cat "$TMP/build_$1.log" >&2
    exit 1
  fi
}

# --- poprawność: test_vectors vs SHA256SUMS ---------------------------------

check_vectors() { # $1 = katalog, $2 = tryb -> "ok" / "fail"
  expected=$(awk -v f="tvecs$2" '$2 == f { print $1 }' "$ROOT/SHA256SUMS")
  got=$( (cd "$ROOT/$1" && ./test/test_vectors"$2") | sha256sum | cut -d' ' -f1)
  if [ -n "$expected" ] && [ "$got" = "$expected" ]; then echo ok; else echo fail; fi
}

# --- wydajność: jedno uruchomienie test_dilithium ----------------------------
# Dopisuje do $3 linię: ntests kg_avg kg_min sg_avg sg_min vf_avg vf_min pk sk sig
# Przy błędzie zapisuje wyjście do $3.err i dopisuje "fail" do $3.status.

bench_once() { # $1 = katalog, $2 = tryb, $3 = plik z przebiegami
  # shellcheck disable=SC2086
  if out=$(cd "$ROOT/$1" && $RUN ./test/test_dilithium"$2" 2>&1); then
    printf '%s\n' "$out" | awk '
      /BENCHMARK RESULTS/ { gsub(/[()]/, "", $4); n = $4 }
      /^KeyGen:/ { s = "kg" } /^Sign:/ { s = "sg" } /^Verify:/ { s = "vf" }
      /Average:/ { avg[s] = $2 }
      /Minimum:/ { min[s] = $2 }
      /CRYPTO_PUBLICKEYBYTES/ { pk = $3 }
      /CRYPTO_SECRETKEYBYTES/ { sk = $3 }
      /^CRYPTO_BYTES/ { sig = $3 }
      END { print n, avg["kg"], min["kg"], avg["sg"], min["sg"], avg["vf"], min["vf"], pk, sk, sig }
    ' >>"$3"
  else
    printf '%s\n' "$out" >"$3.err"
    echo fail >>"$3.status"
  fi
}

# Łączy przebiegi w jedną linię w formacie bench_once + 3 kolumny rozrzutu.
# Średnia = najlepsza (najmniejsza) ze średnich – szum systemu tylko spowalnia,
# więc najlepszy przebieg najlepiej oddaje koszt samego kodu.
# Rozrzut = (najgorsza średnia - najlepsza średnia) / najlepsza średnia [%].
aggregate() { # $1 = plik z przebiegami
  awk '
    NR == 1 { for (i = 1; i <= NF; i++) { lo[i] = $i; hi[i] = $i; first[i] = $i } next }
    { for (i = 1; i <= NF; i++) { if ($i < lo[i]) lo[i] = $i; if ($i > hi[i]) hi[i] = $i } }
    END {
      printf "%s %s %s %s %s %s %s %s %s %s", first[1], lo[2], lo[3], lo[4], lo[5], lo[6], lo[7], first[8], first[9], first[10]
      for (i = 2; i <= 6; i += 2) printf " %.1f", 100 * (hi[i] - lo[i]) / lo[i]
      print ""
    }' "$1"
}

# --- przebieg testów -----------------------------------------------------------

for d in $DIRS; do build "$d"; done

for m in $MODES; do
  for d in $DIRS; do
    log "[$d] Dilithium$m: test_vectors"
    check_vectors "$d" "$m" >"$TMP/${d}_$m.vec"
    : >"$TMP/${d}_$m.runs"
  done
done

# Przeplatanie katalogów i odwracanie kolejności co rundę ogranicza wpływ
# zmian taktowania / temperatury na porównanie.
r=1
while [ "$r" -le "$REPEAT" ]; do
  if [ $((r % 2)) -eq 1 ]; then order="$DIR $BASE"; else order="$BASE $DIR"; fi
  for m in $MODES; do
    for d in $order; do
      log "[$d] Dilithium$m: test_dilithium, runda $r/$REPEAT"
      bench_once "$d" "$m" "$TMP/${d}_$m.runs"
    done
  done
  r=$((r + 1))
done

for m in $MODES; do
  for d in $DIRS; do
    if [ -s "$TMP/${d}_$m.runs" ] && [ ! -e "$TMP/${d}_$m.runs.status" ]; then
      echo ok >"$TMP/${d}_$m.bench"
      aggregate "$TMP/${d}_$m.runs" >"$TMP/${d}_$m.res"
    else
      echo fail >"$TMP/${d}_$m.bench"
    fi
    if [ "$(cat "$TMP/${d}_$m.vec")" != ok ] || [ "$(cat "$TMP/${d}_$m.bench")" != ok ]; then
      FAILED=1
      log "[$d] Dilithium$m: BŁĄD poprawności"
    fi
  done
done

# --- informacje o środowisku -------------------------------------------------

mk_var() { # $1 = katalog, $2 = nazwa zmiennej
  make -C "$ROOT/$1" -p -n -q 2>/dev/null | sed -n "s/^$2 = //p" | head -n1
}

CPU=$(grep -m1 -E '^(model name|Processor|cpu model)' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//')
CORES=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo "?")
CCBIN=$(mk_var "$DIR" CC)
CCVER=$(${CCBIN:-cc} --version 2>/dev/null | head -n1)
FLAGS=$(mk_var "$DIR" CFLAGS)
COMMIT=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo "?")
if [ -n "$(git -C "$ROOT" status --porcelain -- $DIRS 2>/dev/null)" ]; then
  COMMIT="\`$COMMIT\` + niezacommitowane zmiany"
else
  COMMIT="\`$COMMIT\`"
fi

ntests_of() { # $1 = katalog -> liczba prób z pierwszego udanego pomiaru
  f=$(for m in $MODES; do [ -s "$TMP/${1}_$m.res" ] && echo "$TMP/${1}_$m.res"; done | head -n1)
  if [ -n "$f" ]; then cut -d' ' -f1 "$f"; else echo "?"; fi
}
NTESTS=$(ntests_of "$DIR")
NTESTS_BASE=$( [ -n "$BASE" ] && ntests_of "$BASE" || echo "")

# --- raport Markdown ----------------------------------------------------------

mark() { [ "$(cat "$1")" = ok ] && echo "✅" || echo "❌"; }

echo "## Wyniki: \`$DIR\`$( [ -n "$BASE" ] && echo " vs \`$BASE\`") ($(date '+%Y-%m-%d %H:%M'))"
echo
echo "| Parametr | Wartość |"
echo "|---|---|"
echo "| Commit | $COMMIT |"
echo "| CPU | ${CPU:-?} ($CORES rdz.) |"
echo "| Architektura | $(uname -m) |"
echo "| System | $(uname -sr) |"
echo "| Kompilator | ${CCVER:-?} |"
echo "| CFLAGS | \`$FLAGS\` |"
echo "| Governor / boost | $GOVERNOR / $BOOST |"
echo "| Przypięcie do rdzenia | $PIN_INFO |"
if [ -n "$BASE" ]; then
  echo "| Próby na uruchomienie | \`$DIR\`: $NTESTS, \`$BASE\`: $NTESTS_BASE |"
else
  echo "| Próby na uruchomienie | $NTESTS |"
fi
echo "| Uruchomienia na pomiar | $REPEAT |"
echo

if [ -n "$BASE" ] && [ "$NTESTS" != "$NTESTS_BASE" ]; then
  echo "> ⚠️ Różna liczba prób (\`$DIR\`: $NTESTS, \`$BASE\`: $NTESTS_BASE) – sprawdź \`NTESTS\` w \`test/test_dilithium.c\`. Porównanie jest niemiarodajne."
  echo
fi

if [ "$GOVERNOR" != "performance" ] && [ "$GOVERNOR" != "?" ]; then
  echo "> ⚠️ Governor CPU to \`$GOVERNOR\`, a nie \`performance\` – taktowanie zmienia się w trakcie pomiaru, wyniki mogą być zaszumione."
  echo
fi

echo "### Poprawność"
echo
if [ -n "$BASE" ]; then
  echo "| Wariant | \`$DIR\` test_vectors | \`$DIR\` test_dilithium | \`$BASE\` test_vectors | \`$BASE\` test_dilithium |"
  echo "|---|:---:|:---:|:---:|:---:|"
else
  echo "| Wariant | test_vectors (SHA-256) | test_dilithium |"
  echo "|---|:---:|:---:|"
fi
for m in $MODES; do
  row="| Dilithium$m | $(mark "$TMP/${DIR}_$m.vec") | $(mark "$TMP/${DIR}_$m.bench") |"
  [ -n "$BASE" ] && row="$row $(mark "$TMP/${BASE}_$m.vec") | $(mark "$TMP/${BASE}_$m.bench") |"
  echo "$row"
done
echo

echo "### Czasy wykonania [µs]"
echo
echo "Średnia = najlepsza ze średnich z $REPEAT uruchomień, minimum = najszybsze pojedyncze wykonanie,"
echo "rozrzut = różnica między najgorszą a najlepszą średnią. Duży rozrzut oznacza zaszumiony pomiar."
echo
if [ -n "$BASE" ]; then
  echo "| Wariant | Operacja | Średnia | Minimum | op/s | Rozrzut | Średnia \`$BASE\` | Rozrzut \`$BASE\` | Przyspieszenie |"
  echo "|---|---|---:|---:|---:|---:|---:|---:|---:|"
else
  echo "| Wariant | Operacja | Średnia | Minimum | op/s | Rozrzut |"
  echo "|---|---|---:|---:|---:|---:|"
fi
for m in $MODES; do
  res="$TMP/${DIR}_$m.res"
  bres="$TMP/${BASE:-none}_$m.res"
  if [ ! -s "$res" ]; then
    echo "| Dilithium$m | — | błąd | — | — | — |$( [ -n "$BASE" ] && echo ' — | — | — |')"
    continue
  fi
  [ -s "$bres" ] || bres=/dev/null
  awk -v m="$m" -v base="$BASE" '
    NR == FNR { for (i = 1; i <= NF; i++) r[i] = $i; next }
    { for (i = 1; i <= NF; i++) b[i] = $i; hasb = 1 }
    END {
      split("KeyGen Sign Verify", op, " ")
      for (k = 1; k <= 3; k++) {
        a = r[2 * k]; mn = r[2 * k + 1]
        line = sprintf("| Dilithium%s | %s | %.2f | %.2f | %.0f | %s%% |", m, op[k], a, mn, 1e6 / a, r[10 + k])
        if (base != "") {
          if (hasb) line = line sprintf(" %.2f | %s%% | %.2f× |", b[2 * k], b[10 + k], b[2 * k] / a)
          else      line = line " — | — | — |"
        }
        print line
      }
    }' "$res" "$bres"
done
echo

echo "### Rozmiary [B]"
echo
echo "| Wariant | Klucz publiczny | Klucz prywatny | Podpis |"
echo "|---|---:|---:|---:|"
for m in $MODES; do
  res="$TMP/${DIR}_$m.res"
  [ -s "$res" ] && awk -v m="$m" '{ printf "| Dilithium%s | %d | %d | %d |\n", m, $8, $9, $10 }' "$res"
done

if [ "$FAILED" -ne 0 ]; then
  echo
  echo "> ❌ **Co najmniej jeden test poprawności nie przeszedł – czasy mogą być bezwartościowe.**"
  for f in "$TMP"/*.err; do
    [ -e "$f" ] && { log "--- $(basename "$f" .runs.err) ---"; cat "$f" >&2; }
  done
fi

if [ "$ADD_HW" -eq 1 ]; then
  # Czasy ref z laptopa (Dilithium3) trafiają do tabeli porównawczej z Corą.
  LAPTOP_REF=""
  if [ -s "$TMP/ref_3.res" ]; then
    LAPTOP_REF=$(awk '{ print $2, $4, $6 }' "$TMP/ref_3.res")
  fi
  echo
  LAPTOP_REF="$LAPTOP_REF" "$ROOT/bench_cora.sh" || FAILED=1
fi

exit "$FAILED"
