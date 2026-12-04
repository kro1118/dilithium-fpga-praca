#!/bin/sh
# Pomiar Dilithium3 na płytce Cora Z7-10 z raportem w Markdown.
#
# Uruchamia kolejno trzy aplikacje Vitis i zbiera ich wyjście z UART:
#   ref  rawMicro/bench_ref                 kod referencyjny, całość na PS
#   opt  rawMicro/bench_opt                 kod zoptymalizowany, całość na PS
#   hw   keccak_cora/vitis/HW_Dilithium     kod zoptymalizowany, Keccak w PL (AXI DMA)
# Każda aplikacja dostaje własny bitstream i ps7_init ze swojej platformy.
#
# Użycie:
#   ./bench_cora.sh                 # raport na stdout, postęp na stderr
#   ./bench.sh opt ref --add-hw     # to samo, dołączone do raportu z laptopa
#
# Zmienne środowiskowe:
#   XILINX=~/Xilinx/2025.2   katalog instalacji Vitis
#   UART=/dev/ttyUSB1        port szeregowy płytki (domyślnie wykrywany: Digilent, if01)
#   BAUD=115200              prędkość UART
#   TIMEOUT=300              maksymalny czas jednej aplikacji [s]
#   NO_BUILD=1               nie przebudowuj aplikacji (ninja) przed pomiarem
#   LAPTOP_REF="kg sg vf"    średnie czasy ref z laptopa [µs] do tabeli porównawczej
#                            (bench.sh ustawia je sam, gdy wśród katalogów jest ref)
#
# Jeśli aplikacje wypisują linię "Skrot: <64 znaki hex>" (SHAKE256 z pk, sk i podpisów
# wszystkich iteracji), skrypt sprawdza, czy opt i hw dały bit w bit to samo co ref.
#
# Port UART nie może być w tym czasie otwarty w innym programie (picocom, Vitis).
# Kod wyjścia: 0 gdy wszystkie aplikacje przeszły weryfikację podpisów, 1 w przeciwnym razie.

set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
XILINX=${XILINX:-$HOME/Xilinx/2025.2}
XSDB=$XILINX/Vitis/bin/xsdb
NINJA=$XILINX/Vitis/bin/ninja
GNU=$XILINX/gnu/aarch32/lin/gcc-arm-none-eabi/bin
BAUD=${BAUD:-115200}
TIMEOUT=${TIMEOUT:-300}
APPS="ref opt hw"
TMP=$(mktemp -d)
CATPID=""
trap '[ -n "$CATPID" ] && kill "$CATPID" 2>/dev/null; rm -rf "$TMP"' EXIT

FAILED=0

log() { printf '%s\n' "$*" >&2; }
die() { log "$*"; exit 2; }

# --- konfiguracja aplikacji ---------------------------------------------------

app_info() { # $1 = ref/opt/hw -> NAME, DIR, PLAT, BIT, DESC
  case $1 in
    ref) NAME=bench_ref;    DIR=rawMicro/bench_ref
         PLAT=rawMicro/platform;          BIT=design_1_wrapper.bit; DESC="\`ref\` (PS)" ;;
    opt) NAME=bench_opt;    DIR=rawMicro/bench_opt
         PLAT=rawMicro/platform;          BIT=design_1_wrapper.bit; DESC="\`opt\` (PS)" ;;
    hw)  NAME=HW_Dilithium; DIR=keccak_cora/vitis/HW_Dilithium
         PLAT=keccak_cora/vitis/platform; BIT=keccak_cora.bit;      DESC="\`opt\` + Keccak w PL" ;;
  esac
  SDT=$ROOT/$PLAT/export/platform/hw/sdt
  ELF=$ROOT/$DIR/build/$NAME.elf
}

# --- kontrola środowiska ------------------------------------------------------

[ -x "$XSDB" ] || die "Brak xsdb: $XSDB (ustaw XILINX)"

if [ -z "${UART:-}" ]; then
  UART=$(ls /dev/serial/by-id/*Digilent*if01* 2>/dev/null | head -n1 || true)
  [ -n "$UART" ] || die "Nie znaleziono portu UART płytki (podłącz Corę albo ustaw UART=/dev/ttyUSBx)"
fi
UART=$(readlink -f "$UART")
[ -c "$UART" ] || die "Port UART nie istnieje: $UART"

# Drugi program czytający ten sam port zabierałby część danych.
busy=$(find /proc/[0-9]*/fd -lname "$UART" 2>/dev/null | cut -d/ -f3 | sort -u || true)
if [ -n "$busy" ]; then
  log "Port $UART jest otwarty w innym programie – zamknij go przed pomiarem:"
  for p in $busy; do log "  PID $p: $(tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null)"; done
  exit 2
fi

for a in $APPS; do
  app_info "$a"
  [ -f "$SDT/$BIT" ] || die "[$a] Brak bitstreamu: $SDT/$BIT (zbuduj platformę w Vitis)"
  [ -f "$SDT/ps7_init.tcl" ] || die "[$a] Brak ps7_init.tcl: $SDT"
done

# --- budowanie ----------------------------------------------------------------

if [ -z "${NO_BUILD:-}" ]; then
  for a in $APPS; do
    app_info "$a"
    log "[$a] budowanie $NAME"
    if ! PATH="$GNU:$PATH" LD_LIBRARY_PATH="$XILINX/Vitis/lib/lnx64.o" \
         "$NINJA" -C "$ROOT/$DIR/build" >"$TMP/build_$a.log" 2>&1; then
      log "[$a] BŁĄD kompilacji:"
      cat "$TMP/build_$a.log" >&2
      exit 1
    fi
  done
fi

# --- uruchomienie jednej aplikacji na płytce ------------------------------------

run_app() { # $1 = ref/opt/hw -> wyjście UART w $TMP/$1.log
  app_info "$1"
  [ -f "$ELF" ] || die "[$1] Brak $ELF"

  cat >"$TMP/run.tcl" <<EOF
connect
targets -set -nocase -filter {name =~ "APU*"}
rst -system
after 1000
targets -set -nocase -filter {name =~ "xc7z*"}
fpga -file {$SDT/$BIT}
targets -set -nocase -filter {name =~ "APU*"}
source {$SDT/ps7_init.tcl}
ps7_init
ps7_post_config
targets -set -nocase -filter {name =~ "*A9*#0"}
rst -processor
dow {$ELF}
con
disconnect
exit
EOF

  # Odczyt UART musi ruszyć przed startem programu, inaczej zgubimy początek.
  stty -F "$UART" "$BAUD" raw -echo -ixon -ixoff cs8 -cstopb -parenb
  cat "$UART" >"$TMP/$1.log" &
  CATPID=$!

  log "[$1] programowanie płytki i start $NAME"
  if ! "$XSDB" "$TMP/run.tcl" >"$TMP/$1.xsdb" 2>&1; then
    kill "$CATPID" 2>/dev/null || true; CATPID=""
    log "[$1] BŁĄD xsdb:"
    cat "$TMP/$1.xsdb" >&2
    echo fail >"$TMP/$1.status"
    FAILED=1
    return
  fi

  t=0
  status=timeout
  while [ "$t" -lt "$TIMEOUT" ]; do
    if grep -qiE 'BLAD|Błąd|hw_fatal|iteracja' "$TMP/$1.log"; then status=fail; break; fi
    if grep -q '^Verify avg' "$TMP/$1.log"; then status=ok; break; fi
    sleep 1
    t=$((t + 1))
  done
  sleep 1
  kill "$CATPID" 2>/dev/null || true
  wait "$CATPID" 2>/dev/null || true
  CATPID=""

  echo "$status" >"$TMP/$1.status"
  if [ "$status" != ok ]; then
    FAILED=1
    log "[$1] BŁĄD ($status), wyjście UART:"
    tr -d '\r' <"$TMP/$1.log" >&2
  fi
}

# Wynik jednej aplikacji: kg sg vf keccak_cyc iteracje skrot
parse() { # $1 = ref/opt/hw
  tr -d '\r' <"$TMP/$1.log" | awk '
    /^Keccak-f/      { kc = $2 }
    /^KeyGen avg/    { kg = $3 }
    /^Sign +avg/     { sg = $3 }
    /^Verify avg/    { vf = $3 }
    /^[0-9]+\/[0-9]+$/ { it = $0 }
    /^Skrot: [0-9a-f]+$/ { h = $2 }
    END { print (kg ? kg : "-"), (sg ? sg : "-"), (vf ? vf : "-"), (kc ? kc : "-"), (it ? it : "-"), (h ? h : "-") }'
}

for a in $APPS; do
  run_app "$a"
  parse "$a" >"$TMP/$a.res"
done

# --- raport Markdown ------------------------------------------------------------

mark() { [ "$(cat "$TMP/$1.status")" = ok ] && echo "✅" || echo "❌ ($(cat "$TMP/$1.status"))"; }
field() { cut -d' ' -f"$2" "$TMP/$1.res"; }

# Wyrównuje tabelę Markdown ze stdin: każda kolumna dostaje szerokość najdłuższej
# komórki, wyrównanie (lewo / prawo / środek) bierze się z wiersza z kreskami.
# Szerokość liczona w znakach (UTF-8); ✅ i ❌ zajmują w terminalu dwie kolumny.
md_table() {
  LC_ALL=C.UTF-8 awk -F'|' '
    function w(s) { return length(s) + gsub(/[✅❌]/, "&", s) }
    function pad(n) { return n > 0 ? sprintf("%*s", n, "") : "" }
    {
      nf[NR] = NF
      for (i = 2; i < NF; i++) {
        c = $i; gsub(/^ +| +$/, "", c); cell[NR, i] = c
        if (NR != 2 && w(c) > wd[i]) wd[i] = w(c)
      }
    }
    END {
      for (i = 2; i < nf[2]; i++) {
        a = cell[2, i]
        al[i] = (a ~ /^:.*:$/) ? "c" : (a ~ /:$/) ? "r" : "l"
        if (wd[i] < 3) wd[i] = 3
      }
      for (r = 1; r <= NR; r++) {
        line = "|"
        for (i = 2; i < nf[r]; i++) {
          if (r == 2) {
            d = pad(wd[i]); gsub(/ /, "-", d)
            if (al[i] == "r") d = substr(d, 2) ":"
            else if (al[i] == "c") d = ":" substr(d, 3) ":"
            line = line " " d " |"
            continue
          }
          c = cell[r, i]; p = wd[i] - w(c)
          if (al[i] == "r")      c = pad(p) c
          else if (al[i] == "c") c = pad(int(p / 2)) c pad(p - int(p / 2))
          else                   c = c pad(p)
          line = line " " c " |"
        }
        print line
      }
    }'
}

# Zgodność wyników bit w bit: skrót każdej aplikacji porównany ze skrótem ref.
REF_HASH=$(field ref 6)
hash_cell() { # $1 = ref/opt/hw
  h=$(field "$1" 6)
  if [ "$h" = - ]; then
    echo "— (brak linii \`Skrot:\`)"
  elif [ "$1" = ref ]; then
    echo "\`$(printf '%.16s' "$h")…\` (wzorzec)"
  elif [ "$REF_HASH" = - ]; then
    echo "\`$(printf '%.16s' "$h")…\` (brak wzorca)"
  elif [ "$h" = "$REF_HASH" ]; then
    echo "✅ zgodny z \`ref\`"
  else
    echo "❌ różny od \`ref\`"
  fi
}
for a in opt hw; do
  h=$(field "$a" 6)
  if [ "$h" != - ] && [ "$REF_HASH" != - ] && [ "$h" != "$REF_HASH" ]; then
    FAILED=1
    log "[$a] BŁĄD: skrót wyników różni się od ref"
  fi
done

COMMIT=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo "?")
if [ -n "$(git -C "$ROOT" status --porcelain -- dilithium/opt rawMicro keccak_cora 2>/dev/null)" ]; then
  COMMIT="\`$COMMIT\` + niezacommitowane zmiany"
else
  COMMIT="\`$COMMIT\`"
fi
CCVER=$("$GNU/arm-none-eabi-gcc" --version 2>/dev/null | head -n1)

echo "## Wyniki: Cora Z7-10 ($(date '+%Y-%m-%d %H:%M'))"
echo
{
  echo "| Parametr | Wartość |"
  echo "|---|---|"
  echo "| Commit | $COMMIT |"
  echo "| Płytka | Cora Z7-10 (XC7Z010), Cortex-A9 650 MHz |"
  echo "| Keccak w PL | \`Keccak1600.sv\` przez AXI DMA (\`keccak_cora.bit\`) |"
  echo "| Kompilator | ${CCVER:-?} |"
  echo "| Port UART | \`$UART\` |"
} | md_table
echo
echo "### Poprawność"
echo
echo "Weryfikacja: każdy podpis sprawdzony w aplikacji (\`crypto_sign_open\` + porównanie wiadomości)."
echo "Skrót: SHAKE256 z kluczy i podpisów wszystkich iteracji; zgodny ze skrótem \`ref\` oznacza"
echo "identyczne wyniki bit w bit (wszystkie aplikacje mają ten sam deterministyczny generator)."
echo
{
  echo "| Aplikacja | Iteracje | Weryfikacja | Skrót wyników |"
  echo "|---|---:|:---:|---|"
  for a in $APPS; do
    app_info "$a"
    echo "| $DESC | $(field "$a" 5) | $(mark "$a") | $(hash_cell "$a") |"
  done
} | md_table
echo
echo "### Czasy wykonania [µs]"
echo
echo "Cora: średnia z wszystkich iteracji jednego uruchomienia."
echo "Laptop: najlepsza średnia z \`bench.sh\` (kolumna pusta, gdy nie mierzono \`ref\`)."
echo
{
echo "| Operacja | Laptop \`ref\` | Cora \`ref\` | Cora \`opt\` | Cora \`opt\` + Keccak w PL | PL vs Cora \`opt\` | PL vs Cora \`ref\` |"
echo "|---|---:|---:|---:|---:|---:|---:|"
awk -v lap="${LAPTOP_REF:-}" '
  function sp(base, x) { return (base + 0 > 0 && x + 0 > 0) ? sprintf("%.2f×", base / x) : "—" }
  FNR == 1 { f++ }
  { for (k = 1; k <= 3; k++) t[f, k] = $k }
  END {
    n = split(lap, l, " ")
    split("KeyGen Sign Verify", op, " ")
    for (k = 1; k <= 3; k++) {
      lr = (n == 3) ? sprintf("%.2f", l[k]) : "—"
      printf "| %s | %s | %s | %s | %s | %s | %s |\n", op[k], lr, t[1, k], t[2, k], t[3, k], sp(t[2, k], t[3, k]), sp(t[1, k], t[3, k])
    }
  }' "$TMP/ref.res" "$TMP/opt.res" "$TMP/hw.res"
} | md_table
echo
echo "Keccak-f[1600] na PS: $(field opt 4) cykli/permutację."

if [ "$FAILED" -ne 0 ]; then
  echo
  echo "> ❌ **Co najmniej jedna aplikacja nie przeszła – czasy mogą być bezwartościowe.**"
fi

exit "$FAILED"
