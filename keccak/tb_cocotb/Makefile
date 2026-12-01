# Testbench cocotb + Verilator dla Keccak1600
#
#   make                              wszystkie testy
#   make TESTCASE=test_known_answer   jeden test
#   make WAVES=1                      przebiegi do dump.fst (np. gtkwave dump.fst)
#   make RANDOM_SEED=1234             powtórzenie konkretnego przebiegu losowego
#   make N_RANDOM=500                 więcej losowych wiadomości
#
# Wymaga: cocotb 1.9.x (pip install -r requirements.txt) i Verilator >= 5.024.

SIM            ?= verilator
TOPLEVEL_LANG   = verilog
VERILOG_SOURCES = $(abspath ../PrototypVerilog/Keccak1600.sv)
TOPLEVEL        = Keccak1600
MODULE          = test_keccak1600

# Ostrzeżenia lintera nie przerywają kompilacji (WIDTH zgłaszane są w Keccak1600.sv)
EXTRA_ARGS += -Wno-fatal -Wno-WIDTH -Wno-EOFNEWLINE

ifeq ($(WAVES),1)
  EXTRA_ARGS += --trace-fst --trace-structs
endif

N_RANDOM ?= 60
export N_RANDOM

include $(shell cocotb-config --makefiles)/Makefile.sim

# Dodanie złotego modelu SHAKE256 zrobionego wcześniej w C
FIPS202_DIR = ../../dilithium/ref

libfips202.so: $(FIPS202_DIR)/fips202.c $(FIPS202_DIR)/fips202.h
	$(CC) -O2 -shared -fPIC -o $@ $<

sim: libfips202.so
